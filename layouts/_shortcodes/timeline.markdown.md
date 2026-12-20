{{- $data := .Page.Resources.Get (.Get 0) | transform.Unmarshal -}}
{{ range $data.stats }}
- {{ .value }} {{ .label }}
{{- end }}
{{ range $data.months }}
## {{ .name }}
{{ range .events }}
- **{{ with .url }}[{{ end }}{{ .tag }}{{ with .url }}]({{ . }}){{ end }}** ({{ .date }}), {{ .title }}: {{ .text }}
{{- end }}
{{ end }}
