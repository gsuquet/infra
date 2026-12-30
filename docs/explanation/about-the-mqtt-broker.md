# About the MQTT broker

The `mosquitto` component runs one Mosquitto broker that every tenant project can use. A project asks for access in
its tenant file, and the broker, its users and their credentials follow from that file.

## How it works

```yaml
projects:
  - name: zigbee2mqtt
    mqtt:
      topics:
        - topic: zigbee2mqtt/#
          access: readwrite
        - topic: homeassistant/#
          access: readwrite
```

For each project that declares `mqtt`, on a cluster that onboards its tenant:

* the broker gets the user `<tenant>-<project>`, whose ACL lists its topics, `read` or `readwrite`;
* a `Password` generator of External Secrets makes its password once, in the `mosquitto` namespace;
* the project namespace gets a Secret `mqtt` with `url`, `username`, `password` and `ca.crt`, through a SecretStore
  `mqtt` that may read only that password and the broker's CA certificate;
* the broker's network policy lets that namespace in on port 8883.

The broker listens on 8883 with TLS only, from a `cluster-ca` certificate, on a `ClusterIP` Service. Anonymous access
is off.

## Why it works this way

**No password or hash is in Git.** The broker hashes the generated passwords with PBKDF2-SHA512 at 210,000
iterations each time it starts, into a memory volume that only its user reads, since Mosquitto checks the owner and
mode of its password, ACL and key files.

**A change restarts the broker.** Its liveness probe fails when the certificate, the configuration, the ACL or a
password differs from what it started with, so a renewed certificate or a new project takes effect within minutes.

**A project cannot reach another tenant's messages or sessions.** No two tenants share the first level of a topic,
which is never a wildcard, and the broker takes the username as the client ID, so a project cannot take over the
session of another one. A project whose password is not ready yet waits without stopping the broker for the others.

**One broker, one replica.** Mosquitto has no clustering, so the broker is a single-replica workload with its
persistence on a volume.

**A project sees only its own password.** The project namespace reads its Secret through its own store, whose Role
names its password and the CA certificate only, never the broker's key.

## Related

* [About tenants](about-tenants.md): what isolates a tenant project.
* [About seeded secrets](about-seeded-secrets.md): the other stores, for secrets a person seeds.
