{{/*
Expand the name of the chart.
*/}}
{{- define "flame-hub.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Create a default fully qualified app name.
We truncate at 63 chars because some Kubernetes name fields are limited to this (by the DNS naming spec).
If release name contains chart name it will be used as a full name.
*/}}
{{- define "flame-hub.fullname" -}}
{{- if .Values.fullnameOverride }}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- $name := default .Chart.Name .Values.nameOverride }}
{{- if contains $name .Release.Name }}
{{- .Release.Name | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- end }}
{{- end }}

{{/*
Create chart name and version as used by the chart label.
*/}}
{{- define "flame-hub.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Common labels
*/}}
{{- define "flame-hub.labels" -}}
helm.sh/chart: {{ include "flame-hub.chart" . }}
{{ include "flame-hub.selectorLabels" . }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{/*
Selector labels
*/}}
{{- define "flame-hub.selectorLabels" -}}
app.kubernetes.io/name: {{ include "flame-hub.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{/*
Create the name of the service account to use
*/}}
{{- define "flame-hub.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "flame-hub.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}


{{/*
Full image reference for the Hub services: [registry/]repository(:tag|@digest).
global.imageRegistry overrides image.registry; image.digest takes precedence over image.tag.
*/}}
{{- define "flameHub.image" -}}
{{- $image := .Values.image -}}
{{- $registry := default $image.registry (.Values.global).imageRegistry -}}
{{- $reference := printf ":%s" ($image.tag | toString) -}}
{{- if $image.digest -}}
{{- $reference = printf "@%s" ($image.digest | toString) -}}
{{- end -}}
{{- if $registry -}}
{{- printf "%s/%s%s" $registry $image.repository $reference -}}
{{- else -}}
{{- printf "%s%s" $image.repository $reference -}}
{{- end -}}
{{- end -}}

{{- define "flameHub.effectiveSecretName" -}}
{{- if .Values.auth.existingSecret -}}
{{ .Values.auth.existingSecret }}
{{- else -}}
{{ .Values.auth.secretName }}
{{- end -}}
{{- end -}}


{{- define "flameHub.postgresql.host" -}}
{{- required "global.flameHub.postgresql.host is required" .Values.global.flameHub.postgresql.host -}}
{{- end -}}

{{- define "flameHub.postgresql.secretName" -}}
{{- $pg := .Values.global.flameHub.postgresql -}}
{{- $pg.existingSecret | default (required "global.flameHub.postgresql.secretName is required" $pg.secretName) -}}
{{- end -}}


{{/*
Name/host of the chart-managed Redis Service. Read from global.flameHub.redis so the value also resolves inside
subcharts (Helm shares only `global`); the authup subchart reaches it through this helper.
*/}}
{{- define "flameHub.redis.host" -}}
{{- $redis := (((.Values.global).flameHub).redis) | default dict -}}
{{- $redis.host | default (printf "%s-redis" .Release.Name) -}}
{{- end -}}

{{- define "flameHub.redis.port" -}}
{{- $redis := (((.Values.global).flameHub).redis) | default dict -}}
{{- $redis.port | default 6379 -}}
{{- end -}}


{{- define "flameHub.harbor.secretName" -}}
{{- .Values.harbor.existingSecret | default (required "harbor.secretName is required" .Values.harbor.secretName) -}}
{{- end -}}

{{/*
Full name of the seaweedfs subchart release, mirroring its "seaweedfs.fullname" helper
so resource names can be derived from the parent chart context.
*/}}
{{- define "flameHub.seaweedfs.fullname" -}}
{{- if .Values.seaweedfs.fullnameOverride -}}
{{- .Values.seaweedfs.fullnameOverride | trunc 63 | trimSuffix "-" -}}
{{- else -}}
{{- $name := default "seaweedfs" .Values.seaweedfs.nameOverride -}}
{{- if contains $name .Release.Name -}}
{{- .Release.Name | trunc 63 | trimSuffix "-" -}}
{{- else -}}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" -}}
{{- end -}}
{{- end -}}
{{- end -}}

{{/*
Whether the local-dev in-cluster Harbor proxy (hostAliases + socat sidecar + dind
insecure-registry) should be rendered. Truthy only when harborProxy.enabled is set, Harbor
is in-cluster (not externalHarbor), and an internal Harbor host resolves.
*/}}
{{- define "flameHub.harborProxy.enabled" -}}
{{- if and .Values.harborProxy.enabled (not .Values.externalHarbor.enabled) -}}
{{- include "harbor.internalHost" . -}}
{{- end -}}
{{- end -}}

{{/*
Host of the SeaweedFS S3 gateway (served by the all-in-one pod on port 8333).
*/}}
{{- define "flameHub.seaweedfs.s3Host" -}}
{{- printf "%s-all-in-one" (include "flameHub.seaweedfs.fullname" .) -}}
{{- end -}}

{{/*
Name of the Secret holding the SeaweedFS S3 credentials: a user-supplied Secret when
seaweedfs.s3.existingConfigSecret is set, otherwise the one generated by the subchart.
*/}}
{{- define "flameHub.seaweedfs.s3SecretName" -}}
{{- .Values.seaweedfs.s3.existingConfigSecret | default (printf "%s-s3-secret" (include "flameHub.seaweedfs.fullname" .)) -}}
{{- end -}}

{{/*
Validate ingress mode: global path-based ingress and individual service ingresses are mutually exclusive.
*/}}
{{- define "flameHub.validateIngressMode" -}}
{{- $globalIngressEnabled := .Values.global.flameHub.ingress.enabled -}}
{{- $individualIngressEnabled := or
    .Values.clientUI.ingress.enabled
    .Values.serverCore.ingress.enabled
    .Values.serverMessenger.ingress.enabled
    .Values.serverStorage.ingress.enabled
    .Values.serverTelemetry.ingress.enabled
    .Values.authup.server.ingress.enabled
-}}
{{- if and $globalIngressEnabled $individualIngressEnabled -}}
{{- fail "Ingress configuration is mutually exclusive: disable global.flameHub.ingress.enabled or disable individual service ingress settings (clientUI, serverCore, serverMessenger, serverStorage, serverTelemetry, authup)." -}}
{{- end -}}
{{- end -}}

{{/*
authup.server.route.enabled, resolved the way the authup subchart resolves it.
The value is a tpl string (it defaults to global.flameHub.gatewayApi.enabled), so a plain
`if` would read a rendered "false" as a non-empty, and therefore truthy, string. Going
through the subchart's own strict helper keeps what this chart renders around the route -
the Gateway listener and the NGF policies - in agreement with the HTTPRoute the
subchart renders. Yields "true" or "", so it drops straight into an `if`.
*/}}
{{- define "flameHub.authup.routeEnabled" -}}
{{- if .Values.authup.server.enabled -}}
{{- include "authup.flag" (dict "value" .Values.authup.server.route.enabled "context" . "key" "authup.server.route.enabled") -}}
{{- end -}}
{{- end -}}

{{/*
Whether to render the NGINX Gateway Fabric policies (gateway.nginx.org CRDs).
nginxGatewayFabric.snippets implies it, so releases that only set snippets keep their
policies. Yields "true" or "".
*/}}
{{- define "flameHub.ngf.enabled" -}}
{{- $ngf := .Values.global.flameHub.gatewayApi.nginxGatewayFabric -}}
{{- if or $ngf.enabled $ngf.snippets -}}
true
{{- end -}}
{{- end -}}

{{/*
Validate that the goharbor subchart's un-templatable literals still point at the effective
flame-hub PostgreSQL and Harbor names.
*/}}
{{- define "flameHub.validateNames" -}}
{{- if and .Values.harbor.enabled (not .Values.externalHarbor.enabled) -}}
{{- $pgHost := include "flameHub.postgresql.host" . -}}
{{- $pgSecret := include "flameHub.postgresql.secretName" . -}}
{{- $harborSecret := include "flameHub.harbor.secretName" . -}}
{{- $ext := .Values.harbor.database.external -}}
{{- if eq (.Values.harbor.database.type | default "external") "external" -}}
{{- if ne ($ext.host | toString) $pgHost -}}
{{- fail (printf "harbor.database.external.host (%q) must equal the effective PostgreSQL host global.flameHub.postgresql.host (%q)." ($ext.host | toString) $pgHost) -}}
{{- end -}}
{{- if ne ($ext.existingSecret | toString) $pgSecret -}}
{{- fail (printf "harbor.database.external.existingSecret (%q) must equal the effective PostgreSQL secret (%q = global.flameHub.postgresql existingSecret|secretName)." ($ext.existingSecret | toString) $pgSecret) -}}
{{- end -}}
{{- if ne ($ext.username | toString) (.Values.postgresql.auth.username | toString) -}}
{{- fail (printf "harbor.database.external.username (%q) must equal postgresql.auth.username (%q)." ($ext.username | toString) (.Values.postgresql.auth.username | toString)) -}}
{{- end -}}
{{- end -}}
{{- if ne (.Values.harbor.existingSecretAdminPassword | toString) $harborSecret -}}
{{- fail (printf "harbor.existingSecretAdminPassword (%q) must equal the effective Harbor secret (%q = harbor existingSecret|secretName)." (.Values.harbor.existingSecretAdminPassword | toString) $harborSecret) -}}
{{- end -}}
{{- if ne (.Values.harbor.existingSecretSecretKey | toString) $harborSecret -}}
{{- fail (printf "harbor.existingSecretSecretKey (%q) must equal the effective Harbor secret (%q = harbor existingSecret|secretName)." (.Values.harbor.existingSecretSecretKey | toString) $harborSecret) -}}
{{- end -}}
{{- end -}}
{{- end -}}

{{/*
Refuse a clientUI.cookieDomain that reaches authup's own origin without a
clientUI.cookiePrefix to keep the two apart.

The Hub UI and authup's hosted consoles both persist their session under the
SAME cookie names (both run @authup/client-web-kit's store). They stay apart
only while their (name, domain, path) keys differ: authup scopes its records
to the sub-path it is served under, and the UI writes host-only records at
the root. Naming a domain opts the UI out of host-only - the browser then
delivers its records to every subdomain, so a value covering authup's host
puts two writers back on one key. Reads take the FIRST record of a name,
which is the older one, so each side can end up driving on - and
cleanup-revoking - the other's tokens. cookiePrefix (authup >= 1.0.0-beta.64)
namespaces the UI's cookie names apart from authup's own, so the two no
longer share a key even once the domain is widened.

Empty cookieDomain (the default) is host-only and always safe. A value is
only for sharing the session with a sibling host that must read the cookie
itself.
*/}}
{{- define "flameHub.validateCookieDomain" -}}
{{- $domain := .Values.clientUI.cookieDomain | default "" | toString | trim | trimPrefix "." -}}
{{- if $domain -}}
{{- $authupHost := (urlParse (include "flameHub.authup.publicURL" .)).host | splitList ":" | first -}}
{{- if or (eq $authupHost $domain) (hasSuffix (printf ".%s" $domain) $authupHost) -}}
{{- if not (.Values.clientUI.cookiePrefix | default "" | toString | trim) -}}
{{- fail (printf "clientUI.cookieDomain (%q) covers the authup host (%q), so the Hub UI session cookies are delivered into authup's own origin and collide with the console's records under the same names. Set clientUI.cookiePrefix to namespace the UI's cookies apart from authup's (needs authup >= 1.0.0-beta.64 / hub image >= 0.16.1), leave clientUI.cookieDomain empty (host-only cookies), or move authup to a host outside that domain." $domain $authupHost) -}}
{{- end -}}
{{- end -}}
{{- end -}}
{{- end -}}

{{/*
Generate a pair of HTTP (+ optional HTTPS) gateway listeners for a given name and hostname.
Expects a dict with keys: name, hostname, tls (the global TLS config dict).
*/}}
{{- define "flameHub.gatewayListeners" -}}
- name: {{ .name }}-http
  hostname: {{ .hostname | quote }}
  protocol: HTTP
  port: 80
  allowedRoutes:
    namespaces:
      from: Same
{{- if .tls.enabled }}
- name: {{ .name }}-https
  hostname: {{ .hostname | quote }}
  protocol: HTTPS
  port: 443
  tls:
    mode: {{ .tls.mode | default "Terminate" }}
    certificateRefs:
      - name: {{ .tls.certificateRef }}
        {{- if .tls.certificateRefNamespace }}
        namespace: {{ .tls.certificateRefNamespace }}
        {{- end }}
  allowedRoutes:
    namespaces:
      from: Same
{{- end }}
{{- end -}}

{{/*
ResponseHeaderModifier filter (one list item) from global.flameHub.gatewayApi.securityHeaders; empty when unset.
*/}}
{{- define "flameHub.gatewayApi.securityHeadersFilter" -}}
{{- with .Values.global.flameHub.gatewayApi.securityHeaders -}}
- type: ResponseHeaderModifier
  responseHeaderModifier: {{- toYaml . | nindent 4 }}
{{- end -}}
{{- end -}}

{{/*
Return the parentRefs list item for HTTPRoutes targeting the Hub Gateway.
When global.flameHub.gatewayApi.gateway.external is true, references the user-supplied external Gateway;
otherwise references the chart-managed Gateway.
*/}}
{{- define "flame-hub.gateway.parentRefs" -}}
{{- $gw := .Values.global.flameHub.gatewayApi.gateway -}}
{{- $pr := $gw.parentRef | default dict -}}
{{- if default false $gw.external -}}
{{- $name := required "global.flameHub.gatewayApi.gateway.parentRef.name is required when global.flameHub.gatewayApi.gateway.external=true" $pr.name -}}
- group: gateway.networking.k8s.io
  kind: Gateway
  name: {{ $name }}
  {{- if $pr.namespace }}
  namespace: {{ $pr.namespace }}
  {{- end }}
  {{- if $pr.sectionName }}
  sectionName: {{ $pr.sectionName }}
  {{- end }}
{{- else -}}
- name: {{ .Release.Name }}-flame-hub-gateway
{{- end -}}
{{- end -}}

{{/*
Validated SHUTDOWN_DELAY (seconds) of a Hub API service: how long core, storage,
telemetry and messenger keep serving after SIGTERM while /readyz already answers
503, so the Service endpoints / load balancer stop routing to the pod first.
Call with (dict "name" "serverCore" "value" .Values.serverCore.shutdownDelay).
*/}}
{{- define "flameHub.shutdownDelay" -}}
{{- $v := .value | default 0 -}}
{{- if not (or (kindIs "int" $v) (kindIs "int64" $v) (kindIs "float64" $v)) -}}
{{- fail (printf "%s.shutdownDelay must be a number of seconds, got %q." .name ($v | toString)) -}}
{{- end -}}
{{- $n := $v | int -}}
{{- if or (ne ($n | float64) ($v | float64)) (lt $n 0) (gt $n 3600) -}}
{{- fail (printf "%s.shutdownDelay must be a whole number of seconds between 0 and 3600, got %v." .name $v) -}}
{{- end -}}
{{- $n -}}
{{- end -}}

{{/*
terminationGracePeriodSeconds for a Hub API service. After SHUTDOWN_DELAY the
service has a 30-second teardown deadline, so the grace period has to exceed
SHUTDOWN_DELAY + 30 - five seconds of headroom on top.
Same arguments as flameHub.shutdownDelay.
*/}}
{{- define "flameHub.terminationGracePeriodSeconds" -}}
{{- add (include "flameHub.shutdownDelay" . | int) 35 -}}
{{- end -}}
