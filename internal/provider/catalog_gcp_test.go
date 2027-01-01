package provider

import (
	"maps"
	"strings"
	"testing"

	"github.com/hashicorp/terraform-plugin-framework/diag"
	"github.com/hashicorp/terraform-plugin-framework/types"
)

// A bare id gets the badge of a service only if no other service uses the same
// path, parent collections and place included.
func TestResolveBareGCPID(t *testing.T) {
	cat, err := BuiltinCatalog()
	if err != nil {
		t.Fatal(err)
	}
	for _, tc := range []struct{ ref, service string }{
		// told apart by a parent collection or by the place
		{"projects/p/datasets/d", "BigQuery"},
		{"projects/p/datasets/d/tables/t", "BigQuery"},
		{"projects/p/instances/i/tables/t", "Bigtable"},
		{"projects/p/databases/(default)", "Firestore"},
		{"projects/p/zones/z/instances/vm", "Compute Engine"},
		{"projects/p/zones/z/clusters/c", "GKE"},
		{"projects/p/regions/r/clusters/c", "Dataproc"},
		{"projects/p/locations/l/streams/s", "Datastream"},
		{"locations/l/namespaces/p/services/s", "Cloud Run"}, // google_cloud_run_service
		{"projects/p/topics/t", "Pub/Sub topic"},
		{"projects/p/subscriptions/s", "Pub/Sub subscription"},
		{"projects/p/managedZones/z", "Cloud DNS"},

		// the collection alone is enough
		{"projects/p", "GCP project"},
		{"projects/p/locations/l/functions/f", "Cloud Functions"},
		{"projects/p/locations/l/queues/q", "Cloud Tasks"},
		{"projects/p/global/networks/n", "VPC network"},
		{"projects/p/regions/r/subnetworks/s", "Subnet"},
		{"projects/p/global/backendServices/b", "Cloud Load Balancing"},
		{"projects/p/regions/r/backendServices/b", "Cloud Load Balancing"},
		{"projects/p/global/urlMaps/u", "Cloud Load Balancing"},
		{"projects/p/regions/r/forwardingRules/f", "Cloud Load Balancing"},
		{"projects/p/global/firewalls/f", "Firewall rule"},
		{"projects/p/secrets/s", "Secret Manager"},
		{"projects/p/locations/l/secrets/s", "Secret Manager"},

		// shared: no badge
		{"projects/p/locations/l/clusters/c", ""},               // GKE, AlloyDB, Managed Kafka, Redis Cluster
		{"projects/p/instances/i/clusters/c", ""},               // Bigtable cluster, not in the catalog
		{"projects/p/locations/l/services/s", ""},               // Cloud Run, Dataproc Metastore
		{"projects/p/services/s", ""},                           // Monitoring, Service Usage
		{"projects/p/locations/l/namespaces/ns/services/s", ""}, // Service Directory, not in the catalog
		{"projects/p/locations/l/namespaces/ns", ""},            // the same; not the project either
		{"projects/p/locations/l/datasets/d", ""},               // Healthcare, Vertex AI
		{"projects/p/instances/i", ""},                          // Spanner, Bigtable, Cloud SQL
		{"projects/p/locations/l/instances/i", ""},              // Memorystore, Data Fusion, Filestore
		{"projects/p/instances/i/databases/d", ""},              // Cloud SQL, Spanner
		{"projects/p/locations/l/environments/e", ""},           // Composer, Notebooks
		{"projects/p/locations/l/jobs/j", ""},                   // Dataflow, Cloud Run, Batch, Cloud Scheduler
		{"projects/p/locations/l/clusters/c/topics/t", ""},      // Managed Kafka topic
		{"projects/p/locations/l/topics/t", ""},                 // Pub/Sub Lite
		{"projects/p/locations/l/subscriptions/s", ""},          // Pub/Sub Lite, Analytics Hub
		{"projects/p/locations/l/managedZones/z", ""},           // Integration Connectors
	} {
		r := cat.Resolve(tc.ref, "")
		if r.Service != tc.service || r.Matched != (tc.service != "") || r.Cloud != "gcp" {
			t.Errorf("%s: want %q, got %+v", tc.ref, tc.service, r)
		}
		// the type settles every id, shared or not
		if r := cat.Resolve(tc.ref, "google_alloydb_cluster"); r.Service != "AlloyDB" || r.Kind != "database" {
			t.Errorf("%s with a type: got %+v", tc.ref, r)
		}
	}
}

// The host of a self link names the service, also in its regional forms.
func TestResolveGCPSelfLink(t *testing.T) {
	cat, err := BuiltinCatalog()
	if err != nil {
		t.Fatal(err)
	}
	for _, tc := range []struct{ api, path, service string }{
		{"container", "locations/l/clusters/c", "GKE"},
		{"alloydb", "locations/l/clusters/c", "AlloyDB"},
		{"dataproc", "regions/r/clusters/c", "Dataproc"},
		{"managedkafka", "locations/l/clusters/c", "Managed Kafka"},
		{"managedkafka", "locations/l/clusters/c/topics/t", ""},
		{"redis", "locations/l/clusters/c", "Memorystore"},
		{"run", "locations/l/services/s", "Cloud Run"},
		{"metastore", "locations/l/services/s", "Dataproc Metastore"},
		{"servicedirectory", "locations/l/namespaces/ns/services/s", ""},
		{"healthcare", "locations/l/datasets/d", "Healthcare API"},
		{"aiplatform", "locations/l/datasets/d", ""},
		{"pubsub", "topics/t", "Pub/Sub topic"},
		{"pubsub", "subscriptions/s", "Pub/Sub subscription"},
		{"dns", "managedZones/z", "Cloud DNS"},
		{"connectors", "locations/l/managedZones/z", ""},
	} {
		for _, host := range []string{tc.api, "europe-west3-" + tc.api, tc.api + ".europe-west3.rep"} {
			ref := "https://" + host + ".googleapis.com/v1/projects/p/" + tc.path
			if r := cat.Resolve(ref, ""); r.Service != tc.service || r.Matched != (tc.service != "") {
				t.Errorf("%s: want %q, got %+v", ref, tc.service, r)
			}
		}
	}
}

// A path in gcpOwners must lead to an entry, and its bare collection must not
// belong to another one, which would be found first.
func TestGCPOwnersMatchCatalog(t *testing.T) {
	cat, err := BuiltinCatalog()
	if err != nil {
		t.Fatal(err)
	}
	for path, api := range gcpOwners {
		coll := path[strings.LastIndex(path, "/")+1:]
		found := false
		for _, e := range cat.entries {
			for _, m := range e.Match {
				found = found || m == "gcp:"+api+":"+coll
				if m == "gcp:"+coll {
					t.Errorf("%s: %s also matches %q", path, m, e.Service)
				}
			}
		}
		if !found {
			t.Errorf("%s: no entry matches gcp:%s:%s", path, api, coll)
		}
	}
}

// Custom entries for a bare collection apply to every bare id that ends in it.
func TestCustomBareGCPKey(t *testing.T) {
	cat, err := LoadCatalog(`[
	  {"match": ["gcp:clusters"], "service": "Our GKE", "kind": "service", "group_kind": "cluster"},
	  {"match": ["gcp:topics"], "service": "Events"}
	]`)
	if err != nil {
		t.Fatal(err)
	}
	if r := cat.Resolve("projects/p/locations/l/clusters/c", ""); r.Service != "Our GKE" || r.GroupKind != "cluster" {
		t.Errorf("clusters: got %+v", r)
	}
	if r := cat.Resolve("projects/p/topics/t", ""); r.Service != "Events" || r.Kind != "queue" {
		t.Errorf("topics: got %+v", r)
	}
}

func TestSharedGCPIDWarns(t *testing.T) {
	resolve := func(ref, typ string) (identity, diag.Diagnostics) {
		var diags diag.Diagnostics
		null := types.StringNull()
		return resolveIdentity(&catalogHolder{}, "component", "c", types.StringValue(ref), strOrNull(typ), null, null, null, null, nil, false, &diags), diags
	}
	for _, ref := range []string{"projects/p/locations/l/clusters/c", "projects/p/locations/l/services/s", "projects/p/locations/l/namespaces/ns"} {
		if id, diags := resolve(ref, ""); id.Kind != "generic" || id.Service != "" || id.Cloud != "gcp" || diags.WarningsCount() != 1 {
			t.Errorf("%s: got %+v, %v", ref, id, diags)
		} else if want := "Set type to a Terraform resource type that the catalog knows, or set kind, cloud and service directly"; !strings.Contains(diags[0].Detail(), want) {
			t.Errorf("%s: the warning must say what to set, got %q", ref, diags[0].Detail())
		}
		if id, diags := resolve(ref, "google_container_cluster"); id.Kind != "service" || id.Service != "GKE" || len(diags) != 0 {
			t.Errorf("%s with a type: got %+v, %v", ref, id, diags)
		}
	}
}

func TestGCPPlaces(t *testing.T) {
	for _, tc := range []struct {
		ref  string
		meta map[string]string // without id
	}{
		{"projects/p/locations/l/namespaces/ns/services/s", map[string]string{"project": "p", "location": "l", "namespace": "ns", "name": "s"}},
		{"projects/p/locations/l/namespaces/ns", map[string]string{"project": "p", "location": "l", "namespace": "ns", "name": "ns"}},
		{"projects/p/catalogs/c/namespaces/ns/tables/t", map[string]string{"project": "p", "namespace": "ns", "name": "t"}},
		// Cloud Run v1: the namespace is the project
		{"locations/l/namespaces/p/services/s", map[string]string{"project": "p", "location": "l", "name": "s"}},
		{"projects/p/regions/r/subnetworks/s", map[string]string{"project": "p", "region": "r", "name": "s"}},
		{"projects/p/zones/z/instances/i", map[string]string{"project": "p", "zone": "z", "name": "i"}},
		{"projects/p/locations/l/zones/z/networks/n", map[string]string{"project": "p", "location": "l", "zone": "z", "name": "n"}},
		{"projects/p/global/networks/n", map[string]string{"project": "p", "name": "n"}},
		{"projects/p/locations/global/keyRings/k", map[string]string{"project": "p", "location": "global", "name": "k"}},
		// no resource of a project has these inside its id; they are ordinary collections
		{"projects/p/folders/f", map[string]string{"project": "p", "name": "f"}},
		{"projects/p/organizations/o", map[string]string{"project": "p", "name": "o"}},
	} {
		p, ok := ParseRef(tc.ref)
		if !ok {
			t.Errorf("%s: not parsed", tc.ref)
			continue
		}
		tc.meta["id"] = tc.ref
		if !maps.Equal(p.Meta, tc.meta) || p.Name != tc.meta["name"] {
			t.Errorf("%s: got name=%s meta=%v", tc.ref, p.Name, p.Meta)
		}
	}
}
