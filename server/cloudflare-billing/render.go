//go:build ignore

// Render the same checkout page as the Go origin, without any credentials.
package main

import (
	"encoding/json"
	"html/template"
	"os"
	"strings"
)

func main() {
	src, err := os.ReadFile("../lg_paymentwall.go")
	if err != nil {
		panic(err)
	}
	_, section, ok := strings.Cut(string(src), "var lgPaymentwallCheckoutHTML =")
	if !ok {
		panic("missing checkout template")
	}
	_, section, _ = strings.Cut(section, "}).Parse(\x60")
	page, _, ok := strings.Cut(section, "\x60))")
	if !ok {
		panic("unterminated checkout template")
	}
	funcs := template.FuncMap{"js": func(value string) template.JS {
		encoded, err := json.Marshal(value)
		if err != nil {
			panic(err)
		}
		return template.JS(encoded)
	}}
	t := template.Must(template.New("sandbox").Funcs(funcs).Parse(page))
	err = t.Execute(os.Stdout, map[string]any{"Sandbox": true, "Gift": false, "ProductSKU": "pleazyng", "ProjectKey": "__PROJECT__", "UID": "__UID__", "Nonce": "__NONCE__"})
	if err != nil {
		panic(err)
	}
}
