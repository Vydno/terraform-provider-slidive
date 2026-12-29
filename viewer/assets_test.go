package viewer

import (
	"fmt"
	"regexp"
	"slices"
	"strings"
	"testing"
)

// artworkBlock is the only rule besides the theme (:root) that may hold colour
// literals: the fixed colours of the presentation pointer's artwork.
const artworkBlock = "#pointer, #trail, #pointer-menu"

// The CSS named colours. transparent and currentColor are not among them: they
// mean the same in every theme.
const namedColors = `aliceblue|antiquewhite|aqua|aquamarine|azure|beige|bisque|black|blanchedalmond|blue|` +
	`blueviolet|brown|burlywood|cadetblue|chartreuse|chocolate|coral|cornflowerblue|cornsilk|crimson|cyan|` +
	`darkblue|darkcyan|darkgoldenrod|darkgr[ae]y|darkgreen|darkkhaki|darkmagenta|darkolivegreen|darkorange|` +
	`darkorchid|darkred|darksalmon|darkseagreen|darkslateblue|darkslategr[ae]y|darkturquoise|darkviolet|` +
	`deeppink|deepskyblue|dimgr[ae]y|dodgerblue|firebrick|floralwhite|forestgreen|fuchsia|gainsboro|` +
	`ghostwhite|gold|goldenrod|gr[ae]y|green|greenyellow|honeydew|hotpink|indianred|indigo|ivory|khaki|` +
	`lavender|lavenderblush|lawngreen|lemonchiffon|lightblue|lightcoral|lightcyan|lightgoldenrodyellow|` +
	`lightgr[ae]y|lightgreen|lightpink|lightsalmon|lightseagreen|lightskyblue|lightslategr[ae]y|` +
	`lightsteelblue|lightyellow|lime|limegreen|linen|magenta|maroon|mediumaquamarine|mediumblue|` +
	`mediumorchid|mediumpurple|mediumseagreen|mediumslateblue|mediumspringgreen|mediumturquoise|` +
	`mediumvioletred|midnightblue|mintcream|mistyrose|moccasin|navajowhite|navy|oldlace|olive|olivedrab|` +
	`orange|orangered|orchid|palegoldenrod|palegreen|paleturquoise|palevioletred|papayawhip|peachpuff|peru|` +
	`pink|plum|powderblue|purple|rebeccapurple|red|rosybrown|royalblue|saddlebrown|salmon|sandybrown|` +
	`seagreen|seashell|sienna|silver|skyblue|slateblue|slategr[ae]y|snow|springgreen|steelblue|tan|teal|` +
	`thistle|tomato|turquoise|violet|wheat|white|whitesmoke|yellow|yellowgreen`

// #hex and rgb()-like functions; color-mix() is not a literal.
const (
	hexColor  = `#(?:[0-9a-f]{8}|[0-9a-f]{6}|[0-9a-f]{3,4})\b`
	colorFunc = `\b(?:rgba?|hsla?|hwb|lab|lch|oklab|oklch|color)\(`
)

var (
	comment = regexp.MustCompile(`(?s)/\*.*?\*/`)
	// A name counts only as a whole word: not in --white or white-space.
	cssColor = regexp.MustCompile(`(?i)` + hexColor + `|` + colorFunc + `|(?:^|[^\w-])(?:` + namedColors + `)(?:$|[^\w(-])`)

	lineComment = regexp.MustCompile(`(?m)(^|\s)//.*$`)
	// Names are ordinary words in a script or a page, so there they count only
	// as the value of something that takes a colour. 'rgba(' + token is fine.
	scriptColor = regexp.MustCompile(`(?i)` + hexColor + `|` + colorFunc + `\s*[\w.]` +
		`|(?:fill|stroke|color|background|border|outline|shadow|accent|style)[\w-]*['"]?\s*[,:=]\s*['"]?(?:` + namedColors + `)\b`)
)

// cssLiterals returns the declarations of a stylesheet that hold a colour
// literal, except custom properties of the theme and the pointer artwork.
func cssLiterals(css string) []string {
	var found, rules []string // rules: selectors of the open blocks
	css = comment.ReplaceAllString(css, "")
	for css != "" {
		i := strings.IndexAny(css, "{};")
		if i < 0 {
			break
		}
		text, end := strings.Join(strings.Fields(css[:i]), " "), css[i]
		css = css[i+1:]
		if end == '{' {
			rules = append(rules, text)
			continue
		}
		rule := ""
		if len(rules) > 0 {
			rule = rules[len(rules)-1]
		}
		allowed := strings.HasPrefix(text, "--") && (strings.HasPrefix(rule, ":root") || rule == artworkBlock)
		if _, value, ok := strings.Cut(text, ":"); ok && !allowed && cssColor.MatchString(value) {
			found = append(found, fmt.Sprintf("%s { %s }", rule, text))
		}
		if end == '}' && len(rules) > 0 {
			rules = rules[:len(rules)-1]
		}
	}
	return found
}

// scriptLiterals returns the colour literals of a script or an HTML page.
func scriptLiterals(src string) []string {
	src = comment.ReplaceAllString(src, "")
	return scriptColor.FindAllString(lineComment.ReplaceAllString(src, "$1"), -1)
}

func asset(t *testing.T, name string) string {
	t.Helper()
	b, err := Assets.ReadFile(name)
	if err != nil {
		t.Fatal(err)
	}
	return string(b)
}

// Every colour comes from a theme token, so that a theme is one block of
// custom properties.
func TestColorsComeFromTokens(t *testing.T) {
	const hint = "use a token of the :root block in viewer.css (or add one)"
	for _, l := range cssLiterals(asset(t, "viewer.css")) {
		t.Errorf("viewer.css: colour literal in %s: %s", l, hint)
	}
	for _, name := range []string{"viewer.js", "index.html"} {
		for _, l := range scriptLiterals(asset(t, name)) {
			t.Errorf("%s: colour literal %q: %s", name, l, hint)
		}
	}
}

// A mistyped token does not fail in the browser, it silently loses the colour.
func TestTokensAreDefined(t *testing.T) {
	css, js := comment.ReplaceAllString(asset(t, "viewer.css"), ""), asset(t, "viewer.js")
	defined := map[string]bool{}
	for _, m := range regexp.MustCompile(`(--[\w-]+)\s*:`).FindAllStringSubmatch(css, -1) {
		defined[m[1]] = true
	}
	for _, m := range regexp.MustCompile(`var\((--[\w-]+)\s*[,)]`).FindAllStringSubmatch(css+js, -1) {
		if !defined[m[1]] {
			t.Errorf("var(%s) is used but viewer.css does not define it", m[1])
		}
	}
}

func TestColorLiteralsAreFound(t *testing.T) {
	for _, tc := range []struct {
		css  string
		want int
	}{
		{`.a { color: #fff; }`, 1},
		{`.a { color: #0a0f1c80 }`, 1},
		{`.a { background: linear-gradient(RGBA(0, 0, 0, .5), transparent); }`, 1},
		{`.a { color: color-mix(in srgb, var(--accent) 70%, white); }`, 1},
		{`.a { --own: hsl(1 2% 3%); }`, 1},
		{`@media print { .a { color: red; } }`, 1},
		{`@media print { :root { color: black; --ink: black; } }`, 1},
		{`:root { --bg: #000; } .a { color: var(--bg); }`, 0},
		{`:root[data-theme="light"] { --bg: #fff; }`, 0},
		{artworkBlock + ` { --art-ink: #000; }`, 0},
		{`#fade { white-space: nowrap; color: var(--white); } /* #fff */`, 0},
		{`.a { color: currentColor; background: color-mix(in srgb, var(--red) 5%, transparent); }`, 0},
	} {
		if got := cssLiterals(tc.css); len(got) != tc.want {
			t.Errorf("cssLiterals(%q) = %q, want %d", tc.css, got, tc.want)
		}
	}
	for _, src := range []string{
		`var c = '#0b1020';`, `ctx.strokeStyle = 'rgba(1, 2, 3, .5)';`, `ctx.fillStyle = 'red';`,
		`'<path fill="white"/>'`, `svgEl('path', { stroke: 'black' })`, `e.style.setProperty('--accent', 'gold')`,
	} {
		if len(scriptLiterals(src)) != 1 {
			t.Errorf("scriptLiterals(%q) found nothing", src)
		}
	}
	clean := []string{
		`location.hash = '#/' + ids;`, `document.querySelector('#minimap')`, `// a red dot, fill: red`,
		`'<path fill="none" stroke="currentColor"/>'`, `kind + ': red'`, `'rgba(' + rgb + ', 1)'`,
	}
	if i := slices.IndexFunc(clean, func(s string) bool { return len(scriptLiterals(s)) > 0 }); i >= 0 {
		t.Errorf("scriptLiterals(%q) = %q, want none", clean[i], scriptLiterals(clean[i]))
	}
}
