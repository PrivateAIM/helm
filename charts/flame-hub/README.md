# FLAME Hub Helm Chart
The FLAME Hub Chart provides a default configuration in `values.yaml` but is meant to be installed with your own adjusted override values file, e.g. `values_local.yaml`.
You can use the chart's Harbor or an external Harbor instance.

## Storage
The chart will use whichever storage class is the default in your cluster, unless you specify otherwise in the values.

## Ingress
See the `values.yaml` for ingress options. The default ingress configuration will use path-based routing for all services except Harbor (which requires its own hostname). You will have to provide an extra (sub)domain if you want to use the harbor component of this chart.
The ingress resources provided generally only provide HTTP listeners. The `publicHttps` field in the values just specifies if public URLs will be constructed using the `https://` prefix.

## Gateway API
[Gateway API](https://gateway-api.sigs.k8s.io/) is an alternative to Ingress, built for [NGINX Gateway Fabric](https://docs.nginx.com/nginx-gateway-fabric/) (NGF). Enable it for all services with `global.flameHub.gatewayApi.enabled`, or per service with `<service>.gatewayApi.enabled`; hostnames and paths stay in each service's section (authup: `authup.server.route`).

- With NGF, set `global.flameHub.gatewayApi.nginxGatewayFabric.enabled` for the keep-alive, proxy buffer, timeout and body size policies, and keep `snippets` on for the request header buffers the session cookies need (requires `nginxGateway.snippets.enable` in NGF).
- With other Gateway implementations, configure the equivalents yourself (upload size and timeouts for Harbor and server-storage, large request header buffers).
- Every route gets browser security headers from `global.flameHub.gatewayApi.securityHeaders`.

## Credentials
> 🔐 **By default** this chart generates random passwords on install.

The chart manages credentials in three Kubernetes Secrets. On install it reuses each Secret if
it already exists, otherwise it creates it with random values. Each Secret can be overridden — set
individual values in `values.yaml`, rename it, or bring your own pre-populated Secret.

| Secret | Type | Keys | Rename / bring your own |
| --- | --- | --- | --- |
| `flame-hub-auth` | `Opaque` | `rabbitmq-password`, `redis-password`, `grafana-admin-password`, `authup-admin-password`, `authup-client-secret`, `redis-connection-string`, `rabbitmq-connection-string` | `auth.secretName` / `auth.existingSecret` |
| `flame-hub-pg` | `kubernetes.io/basic-auth` | `username`, `password` (also read by Harbor's DB and the authup subchart) | `global.flameHub.postgresql.secretName` / `.existingSecret` |
| `flame-hub-harbor` | `Opaque` | `harbor-admin-password`, `secretKey` (exactly 16 chars — goharbor requirement; encrypts robot tokens and replication creds, so it must survive upgrades), `harbor-connection-string` | `harbor.secretName` / `harbor.existingSecret` |

`secretName` renames the chart-managed Secret (still auto-populated). `existingSecret` instead makes
the chart **read** a Secret you created beforehand — nothing is generated, so it must already contain
every key above.

### Accessing an auto-generated credential

For example, the Harbor admin password:

```bash
kubectl get secret flame-hub-harbor -o jsonpath='{.data.harbor-admin-password}' | base64 -d && echo
```
View the default admin password for the FLAME Hub with:
```bash
kubectl get secret flame-hub-auth -o jsonpath='{.data.authup-admin-password}' | base64 -d && echo
```

> **Note:** If authentication in the WebUI fails, make sure your browser trusts the TLS certificate of the page.

> **Note:** The chart-managed Secrets carry `helm.sh/resource-policy: keep`, so they are not removed on `helm uninstall` — the same lifecycle as the retained PVCs.

## Mirroring the Node images

FLAME Nodes often cannot reach the internet, but they can reach the Hub's Harbor. With `nodeImageSync.enabled`, [hub-seeder](https://github.com/PrivateAIM/hub-seeder) `sync-node-images` runs after every install and upgrade of this chart (a Helm `post-install,post-upgrade` hook Job): it keeps the Harbor project `node-images` filled with every image a released `flame-node` chart lists (`artifacthub.io/images`, written by this repository's release workflow), plus the chart itself, via one pull replication policy per upstream repository. A Node then installs with the Node chart's `values_harbor.yaml` (adjust the registry host to your Harbor). See the hub-seeder README for details.

A failed sync does not fail the release: the Job logs the errors, ends with an `ERROR: node image sync FAILED` line and exits 0. Check it after an upgrade; the Job stays until the next upgrade. Node charts released between two Hub upgrades are mirrored by the next Hub upgrade; to sync earlier, force an upgrade.

Start with `nodeImageSync.dryRun: true`.

## Running Multiple Releases in the Same Namespace

Most resources are release-scoped (prefixed with the release name), so several installs can normally coexist in one namespace. **However, some subcharts cannot template values, so we need to provide them with hardcoded ones.** For example, the goharbor chart cannot template its Postgres service name and secret name. The FLAME-Hub comes with working defaults, but running multiple instances in one namespace requires action.

You must give each release its own value for:

| Value | Default | What it names |
| --- | --- | --- |
| `global.flameHub.postgresql.host` | `postgresql` | The headless PostgreSQL Service |
| `global.flameHub.postgresql.secretName` | `flame-hub-pg` | The chart-managed PostgreSQL credential Secret |
| `harbor.expose.clusterIP.name` | `harbor` | The in-cluster Harbor Service (goharbor cannot template it; `harbor.internalHost` reads it) |
| `harbor.database.external.host` | `postgresql` | Harbor's DB host — **must match** `global.flameHub.postgresql.host` |
| `harbor.database.external.existingSecret` | `flame-hub-pg` | Harbor's DB secret — **must match** the effective PostgreSQL secret |
| `auth.secretName` | `flame-hub-auth` | central chart secret for other service credentials |
| `authup.auth.existingSecret` | `flame-hub-auth` | subchart reference — **must match** `auth.secretName` |
| `authup.externalRedis.existingSecret` | `flame-hub-auth` | subchart reference (reads `redis-connection-string`) — **must match** `auth.secretName` |
| `rabbitmq.auth.existingPasswordSecret` | `flame-hub-auth` | subchart reference — **must match** `auth.secretName` |
| `grafana.admin.existingSecret` | `flame-hub-auth` | subchart reference — **must match** `auth.secretName` |
| `harbor.secretName` | `flame-hub-harbor` | Harbor's own credentials Secret (admin password, core `secretKey`, connection string) |
| `harbor.existingSecretAdminPassword` | `flame-hub-harbor` | goharbor reference — **must match** the effective Harbor secret (`harbor.existingSecret` when set, otherwise `harbor.secretName`) |
| `harbor.existingSecretSecretKey` | `flame-hub-harbor` | goharbor reference — **must match** the effective Harbor secret (`harbor.existingSecret` when set, otherwise `harbor.secretName`) |
| `harbor.core.secretName` | `flame-hub-harbor-token` | Harbor's token-signing certificate Secret (generated once by the chart) |
| `harbor.expose.tls.secret.secretName` | `flame-hub-harbor-nginx-tls` | Harbor's nginx TLS Secret (generated once by the chart) |
| `harbor.caSecretName` | `flame-hub-harbor-nginx-tls` | goharbor reference for the core's CA download — **must match** `harbor.expose.tls.secret.secretName` |
| `harbor.registry.credentials.existingSecret` | `flame-hub-harbor-registry` | Harbor's registry credentials Secret (`REGISTRY_PASSWD`, `REGISTRY_HTPASSWD`; generated once by the chart) |

If you bring your own Harbor Secret via `harbor.existingSecret`, the two `harbor.existingSecret*`
references above must point at that supplied Secret.

If you bring your own PostgreSQL Secret via `global.flameHub.postgresql.existingSecret`, that name must be unique per release too, and Harbor's `database.external.existingSecret` must point at the same secret. The Secret must contain both a `username` and a `password` key (goharbor reads the `password` key directly).

## Installing the FLAME Hub Chart

### 1. Option: Official Chart Repo
```bash
helm repo add flame https://PrivateAIM.github.io/helm
helm repo update
```
Create your custom values file (see the [chart's README](https://github.com/PrivateAIM/helm/tree/master/charts/flame-hub))
```bash
helm install <release-name> -f <values-file> flame/hub
```

### 2. Option: Chart Source Code
> Choose this option if you want to
>
> a) modify not only the chart values, but also the chart files.
>
> b) run the newest, not yet released version of the chart.
```bash
git clone https://github.com/PrivateAIM/helm.git
cd helm
```

```bash
cd charts/flame-hub
```
Create your custom values file or copy the suggested minimal example.
```bash
cp values_min.yaml <my-custom-values-file>
```
Install the Chart with the custom values file.

```bash
helm install <release-name> -f <my-custom-values-file> .
```
