package viewer

import (
	"regexp"
	"testing"
)

var (
	// {} that is a value; `) {}` is the empty body of a function.
	emptyLiteral = regexp.MustCompile(`[\w$]*\s*[^\s)]\s*\{\s*\}`)
	// A literal with a name: name = {...} or name: {...}.
	namedLiteral = regexp.MustCompile(`([\w$]+)['"]?\s*[:=]\s*\{`)
	// A lookup: name[index], or {...}[index] on the literal itself.
	lookup      = regexp.MustCompile(`([\w$]+|\})\[\s*([^\]]+)`)
	fixedLookup = regexp.MustCompile(`^(?:\d+|'[^']*'|"[^"]*")\s*$`)
)

// Literals that are looked up only by values the viewer itself lists.
var ownKeys = map[string]string{
	"TOOL":       "icon names passed to toolButton",
	"FOLD_ICONS": "the two buttons of buildTree",
	"f":          "field names of FIELD",
	"keys":       "e.key, after an `in` check, and only for browser key names",
	"}[c":        "the characters matched by md()",
	"}[e.key":    "browser key names",
}

// plainTables returns the places of a script where an object literal serves
// as a lookup table.
func plainTables(js string) []string {
	js = lineComment.ReplaceAllString(comment.ReplaceAllString(js, ""), "$1")
	found := emptyLiteral.FindAllString(js, -1)
	literal := map[string]bool{"}": true}
	for _, m := range namedLiteral.FindAllStringSubmatch(js, -1) {
		literal[m[1]] = true
	}
	for _, m := range lookup.FindAllStringSubmatch(js, -1) {
		if literal[m[1]] && !fixedLookup.MatchString(m[2]) && ownKeys[m[1]] == "" && ownKeys[m[0]] == "" {
			found = append(found, m[0]+"]")
		}
	}
	return found
}

// An object literal inherits constructor, toString, ... so as a table keyed by
// ids from the diagram it answers for a block that is not in it. dict() does not.
//
// This reads the source text, not the program. It rules out every empty
// literal, whatever it is for, and a filled one that is indexed under the name
// it was given. It cannot see a literal that reaches its lookup under another
// name, or an object that comes from elsewhere (JSON.parse, the spec).
func TestLookupTablesHaveNoPrototype(t *testing.T) {
	for _, f := range plainTables(asset(t, "viewer.js")) {
		t.Errorf("viewer.js: %q: make the table with dict(), or add it to ownKeys if only the viewer's own constants are looked up", f)
	}
}

func TestPlainTablesAreFound(t *testing.T) {
	for _, src := range []string{
		`var seen = {};`, `var a = 1, seen = { };`, `x = x || {};`, `L = { cards: {} };`, `return {};`, `f({});`, `[{}]`,
		`var NAMES = { a: 'A' }; g(NAMES[c.kind]);`, "var NAMES = {\n  a: 'A'\n}; g(NAMES[id]);",
		`var o = { names: { a: 1 } }; g(o.names[id]);`, `var n = { a: 1 }['x' + id];`,
	} {
		if len(plainTables(src)) == 0 {
			t.Errorf("plainTables(%q) found nothing", src)
		}
	}
	for _, src := range []string{
		`var seen = dict(); seen[id] = true;`, `var NAMES = dict({ a: 'A' }); g(NAMES[id]);`,
		`var p = { x: 1 }; g(p.x, p['x']);`, `function noop() {}`, `var list = [1]; g(list[i]);`,
		`// a plain {} here`, `/* {} */`, "if (a) { b(); }\n[x, y].forEach(f);",
	} {
		if got := plainTables(src); len(got) > 0 {
			t.Errorf("plainTables(%q) = %q, want none", src, got)
		}
	}
}
