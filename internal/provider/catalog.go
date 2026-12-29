package provider

import (
	_ "embed"
	"encoding/json"
	"fmt"
	"regexp"
	"strings"
	"sync"
)

// The catalog maps cloud-specific identifiers to the provider-neutral
// vocabulary (kind / group kind) plus a display label (service) and cloud.
//
// An entry matches "keys" derived from what the user passed:
//   type:<terraform resource type>   from the `type` attribute (any provider)
//   aws:<service>[:<resource type>]  from an ARN or a bare EC2 id in `ref`
//   azure:<namespace>/<type>[/<sub>] from an Azure resource ID in `ref`
//   gcp:[<api>:]<collection>         from a GCP id / self_link in `ref`
// A trailing "*" makes a fallback pattern (e.g. "type:aws_*" sets only the cloud).

//go:embed catalog.json
var builtinCatalogJSON []byte

type CatalogEntry struct {
	Match     []string `json:"match"`
	Cloud     string   `json:"cloud,omitempty"`
	Service   string   `json:"service,omitempty"`
	Kind      string   `json:"kind,omitempty"`
	GroupKind string   `json:"group_kind,omitempty"`
}

type Catalog struct{ entries []CatalogEntry } // custom entries first, then built-in

var (
	builtinOnce sync.Once
	builtinCat  *Catalog
	builtinErr  error
)

// BuiltinCatalog is used when the provider block sets no custom catalog.
func BuiltinCatalog() (*Catalog, error) {
	builtinOnce.Do(func() { builtinCat, builtinErr = LoadCatalog("") })
	return builtinCat, builtinErr
}

// LoadCatalog parses the built-in catalog plus an optional custom one (JSON
// array of entries). Custom entries take precedence.
func LoadCatalog(custom string) (*Catalog, error) {
	var builtin []CatalogEntry
	if err := json.Unmarshal(builtinCatalogJSON, &builtin); err != nil {
		return nil, fmt.Errorf("built-in catalog: %w", err)
	}
	if err := normalize("built-in catalog", builtin); err != nil {
		return nil, err
	}
	var own []CatalogEntry
	if strings.TrimSpace(custom) != "" {
		if err := json.Unmarshal([]byte(custom), &own); err != nil {
			return nil, fmt.Errorf("catalog must be a JSON array of {match, cloud, service, kind, group_kind} objects: %w", err)
		}
		if err := normalize("catalog", own); err != nil {
			return nil, err
		}
	}
	return &Catalog{entries: append(own, builtin...)}, nil
}

func normalize(src string, es []CatalogEntry) error {
	for i := range es {
		e := &es[i]
		if len(e.Match) == 0 {
			return fmt.Errorf("%s entry %d: match must list at least one key", src, i)
		}
		for j, m := range e.Match {
			if !strings.Contains(m, ":") {
				return fmt.Errorf("%s entry %d: match %q must look like type:<resource type>, aws:..., azure:..., gcp:... or <prefix>:<rest>", src, i, m)
			}
			e.Match[j] = strings.ToLower(strings.TrimSpace(m))
		}
		if e.Kind != "" {
			if err := oneOf(fmt.Sprintf("%s entry %d: kind", src, i), e.Kind, componentKind); err != nil {
				return err
			}
		}
		if e.GroupKind != "" {
			if err := oneOf(fmt.Sprintf("%s entry %d: group_kind", src, i), e.GroupKind, groupKind); err != nil {
				return err
			}
		}
	}
	return nil
}

// Resolved is what the catalog could tell about a ref/type.
type Resolved struct {
	Cloud, Service, Kind, GroupKind string
	Name                            string            // resource name parsed from ref (title fallback)
	Meta                            map[string]string // region, account, ... parsed from ref
	Matched                         bool              // an exact (non-wildcard) entry matched
	Keys                            []string          // lookup keys, for error messages
}

// Resolve looks up a ref and/or terraform resource type. Candidates are tried
// most specific first (explicit type, then ref keys); every matching entry
// fills only the fields still empty, so a custom entry can override just the
// label and inherit the rest from the built-in one. Wildcard entries are
// consulted only after all exact matches.
func (c *Catalog) Resolve(ref, tfType string) Resolved {
	var r Resolved
	if tfType != "" {
		r.Keys = append(r.Keys, "type:"+strings.ToLower(tfType))
	}
	if ref != "" {
		if p, ok := ParseRef(ref); ok {
			r.Cloud, r.Name, r.Meta = p.Cloud, p.Name, p.Meta
			r.Keys = append(r.Keys, p.Keys...)
		}
	}
	for _, exact := range []bool{true, false} {
		for _, k := range r.Keys {
			for _, e := range c.entries {
				for _, m := range e.Match {
					if !matchKey(m, k, exact) {
						continue
					}
					if exact {
						r.Matched = true
					}
					fill(&r.Cloud, e.Cloud)
					fill(&r.Service, e.Service)
					fill(&r.Kind, e.Kind)
					fill(&r.GroupKind, e.GroupKind)
					break
				}
			}
		}
	}
	return r
}

func fill(dst *string, v string) {
	if *dst == "" {
		*dst = v
	}
}

func matchKey(pattern, key string, exact bool) bool {
	if exact {
		return pattern == key
	}
	return strings.HasSuffix(pattern, "*") && strings.HasPrefix(key, strings.TrimSuffix(pattern, "*"))
}

// ------------------------------------------------------------- ref parsing

// ParsedRef is a cloud identifier decomposed into lookup keys (most specific
// first) and facts worth showing (region, account, ...).
type ParsedRef struct {
	Cloud string
	Keys  []string
	Name  string
	Meta  map[string]string
}

var ec2ID = regexp.MustCompile(`^(vpc|subnet|igw|nat|i|sg|tgw|vpce|eni|rtb|eigw|pcx)-[0-9a-f]{8,17}$`)

var ec2Types = map[string]string{
	"vpc": "vpc", "subnet": "subnet", "igw": "internet-gateway", "nat": "natgateway", "i": "instance",
	"sg": "security-group", "tgw": "transit-gateway", "vpce": "vpc-endpoint", "eni": "network-interface",
	"rtb": "route-table", "eigw": "egress-only-internet-gateway", "pcx": "vpc-peering-connection",
}

// ParseRef understands AWS ARNs and bare EC2 ids, Azure resource IDs and GCP
// resource names / self links. Anything else (Cloudflare, Kubernetes ids are
// opaque) returns false; use the `type` attribute for those.
func ParseRef(ref string) (ParsedRef, bool) {
	ref = strings.TrimSpace(ref)
	switch {
	case strings.HasPrefix(ref, "arn:"):
		return parseARN(ref)
	case ec2ID.MatchString(ref):
		typ := ec2Types[ref[:strings.Index(ref, "-")]]
		return ParsedRef{Cloud: "aws", Keys: []string{"aws:ec2:" + typ, "aws:ec2"}, Name: ref, Meta: map[string]string{"id": ref}}, true
	case strings.HasPrefix(strings.ToLower(ref), "/subscriptions/"):
		return parseAzure(ref)
	default:
		return parseGCP(ref)
	}
}

// arn:partition:service:region:account:resource, where resource is
// "name", "type/name...", "type:name..." or "/type/..." (API Gateway).
func parseARN(ref string) (ParsedRef, bool) {
	parts := strings.SplitN(ref, ":", 6)
	if len(parts) != 6 || parts[2] == "" {
		return ParsedRef{}, false
	}
	svc, region, account := strings.ToLower(parts[2]), parts[3], parts[4]
	segs := strings.FieldsFunc(parts[5], func(r rune) bool { return r == '/' || r == ':' })
	p := ParsedRef{Cloud: "aws", Meta: map[string]string{"arn": ref}}
	if region != "" {
		p.Meta["region"] = region
	}
	if account != "" {
		p.Meta["account"] = account
	}
	hasType := strings.ContainsAny(strings.TrimPrefix(parts[5], "/"), "/:") || strings.HasPrefix(parts[5], "/")
	if hasType && len(segs) > 0 {
		p.Keys = append(p.Keys, "aws:"+svc+":"+strings.ToLower(segs[0]))
		rest := segs[1:]
		switch {
		case svc == "elasticloadbalancing" && len(rest) >= 2: // loadbalancer/app/<name>/<id>
			p.Name = rest[1]
		case svc == "ecs" && len(rest) > 0: // service/<cluster>/<name>
			p.Name = rest[len(rest)-1]
		case len(rest) > 0:
			p.Name = rest[0]
		}
	} else if len(segs) > 0 {
		p.Name = segs[0]
	}
	p.Keys = append(p.Keys, "aws:"+svc)
	if p.Name != "" {
		p.Meta["name"] = p.Name
	}
	return p, true
}

// parseAzure reads an Azure resource id of the form
// /subscriptions/{sub}[/resourceGroups/{rg}[/providers/{ns}/{type}/{name}[/{type}/{name}...]]].
func parseAzure(ref string) (ParsedRef, bool) {
	segs := strings.Split(strings.Trim(ref, "/"), "/")
	if len(segs) < 2 {
		return ParsedRef{}, false
	}
	p := ParsedRef{Cloud: "azure", Meta: map[string]string{"id": ref, "subscription": segs[1]}, Name: segs[1]}
	if len(segs) == 2 {
		p.Keys = []string{"azure:subscriptions"}
		return p, true
	}
	if len(segs) >= 4 && strings.EqualFold(segs[2], "resourceGroups") {
		p.Meta["resource_group"] = segs[3]
		p.Name = segs[3]
		if len(segs) == 4 {
			p.Keys = []string{"azure:resourcegroups"}
			return p, true
		}
	}
	prov := -1
	for i, s := range segs {
		if strings.EqualFold(s, "providers") {
			prov = i
		}
	}
	if prov < 0 || prov+3 >= len(segs) {
		return ParsedRef{}, false
	}
	ns := segs[prov+1]
	var types []string
	for i := prov + 2; i+1 < len(segs); i += 2 {
		types = append(types, segs[i])
		p.Name = segs[i+1]
	}
	for n := len(types); n >= 1; n-- { // most specific (child resource) first
		p.Keys = append(p.Keys, strings.ToLower("azure:"+ns+"/"+strings.Join(types[:n], "/")))
	}
	p.Meta["name"] = p.Name
	return p, true
}

// gcpOwners names the API behind a bare GCP id whose last collection says too
// little: Managed Kafka has topics as well as Pub/Sub, five services have
// clusters. The key is the id without its names, so parent collections and the
// place count. A path is listed only if a single service with a catalog entry
// uses it (checked against Google's API discovery documents and the ids of the
// google provider). Paths that are shared stay out, and resolve only by type or
// self link:
//
//	projects/locations/clusters   GKE, AlloyDB, Managed Kafka, Redis Cluster, ...
//	projects/locations/services   Cloud Run, Dataproc Metastore, Data Connect, ...
//	projects/locations/datasets   Healthcare, Vertex AI, Translation, ...
//	projects/instances            Spanner, Bigtable, Cloud SQL
//	projects/instances/databases  Cloud SQL (its provider id), Spanner (its API name)
var gcpOwners = map[string]string{
	"projects/datasets":             "bigquery",
	"projects/datasets/tables":      "bigquery",
	"projects/instances/tables":     "bigtableadmin",
	"projects/databases":            "firestore",
	"projects/topics":               "pubsub",
	"projects/subscriptions":        "pubsub",
	"projects/managedzones":         "dns",
	"projects/zones/instances":      "compute",
	"projects/zones/clusters":       "container", // GKE before it had locations
	"projects/regions/clusters":     "dataproc",
	"projects/locations/streams":    "datastream",
	"locations/namespaces/services": "run", // v1; under projects/ it is Service Directory
}

// gcpRegionPrefix is the location in a regional host such as
// us-central1-run.googleapis.com.
var gcpRegionPrefix = regexp.MustCompile(`^([a-z]+-[a-z]+[0-9]+|us|eu|global)-`)

// gcpService reads the API from a host without its ".googleapis.com":
// "run", "us-central1-run" and "run.us-central1.rep" are all "run".
func gcpService(host string) string {
	name, _, _ := strings.Cut(host, ".")
	return gcpRegionPrefix.ReplaceAllString(name, "")
}

// parseGCP reads projects/{p}/[regions|zones|locations/{l}|global]/{collection}/{name}...,
// optionally as https://<api>.googleapis.com/... or https://www.googleapis.com/<api>/<version>/...
//
// The API comes from the host of a self link, and for a bare id from gcpOwners.
// A bare id that several services share yields only gcp:<collection>, which the
// built-in catalog does not list for such collections.
func parseGCP(ref string) (ParsedRef, bool) {
	path, api := ref, ""
	if rest, ok := strings.CutPrefix(ref, "https://"); ok {
		host, after, _ := strings.Cut(rest, "/")
		if !strings.HasSuffix(host, "googleapis.com") {
			return ParsedRef{}, false
		}
		segs := strings.Split(after, "/")
		if host == "www.googleapis.com" && len(segs) >= 2 {
			api, segs = segs[0], segs[2:]
		} else {
			api = strings.TrimSuffix(host, ".googleapis.com")
			for len(segs) > 0 && segs[0] != "projects" && segs[0] != "locations" && len(segs) > 2 {
				segs = segs[1:] // drop "sql/v1beta4" style prefixes
			}
		}
		path = strings.Join(segs, "/")
	} else if !strings.HasPrefix(ref, "projects/") && !strings.HasPrefix(ref, "locations/") {
		return ParsedRef{}, false
	}

	segs := strings.Split(strings.Trim(path, "/"), "/")
	p := ParsedRef{Cloud: "gcp", Meta: map[string]string{"id": ref}}
	var colls, words []string // words: colls and places, that is the id without its names
	namespace := ""
	for i := 0; i < len(segs); i++ {
		s := segs[i]
		if s == "global" {
			words = append(words, s)
			continue
		}
		if i+1 >= len(segs) {
			break
		}
		v := segs[i+1]
		i++
		words = append(words, strings.ToLower(s))
		switch s {
		case "projects":
			p.Meta["project"], p.Name = v, v
		case "regions", "zones", "locations":
			p.Meta[strings.TrimSuffix(s, "s")] = v
		case "namespaces":
			namespace = v
		default:
			colls = append(colls, strings.ToLower(s))
			p.Name = v
		}
	}
	switch {
	case namespace == "":
	case p.Meta["project"] == "": // Cloud Run v1: the namespace is the project
		p.Meta["project"] = namespace
	default:
		p.Meta["namespace"] = namespace
		if len(colls) == 0 { // the namespace itself: not a project, and no key names it
			p.Name = namespace
			p.Meta["name"] = p.Name
			return p, true
		}
	}
	if len(colls) == 0 {
		if p.Meta["project"] == "" {
			return ParsedRef{}, false
		}
		colls = []string{"projects"}
	}
	last := colls[len(colls)-1]
	var owner string
	if api != "" {
		api = strings.ToLower(api)
		p.Keys = append(p.Keys, "gcp:"+api+":"+last)
		owner = gcpService(api)
	} else {
		owner = gcpOwners[strings.Join(words, "/")]
	}
	p.Keys = append(p.Keys, "gcp:"+last)
	// A derived API comes last, so that a custom entry for the collection keeps
	// winning over the built-in one, as it did before the API was derived.
	if owner != "" && owner != api {
		p.Keys = append(p.Keys, "gcp:"+owner+":"+last)
	}
	p.Meta["name"] = p.Name
	return p, true
}
