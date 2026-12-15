<!--
SPDX-FileCopyrightText: 2026 missing-foss

SPDX-License-Identifier: GPL-3.0-or-later
-->

# Trobar for Garmin

[![OpenSSF Scorecard](https://api.securityscorecards.dev/projects/github.com/missing-foss/trobar-garmin/badge)](https://securityscorecards.dev/viewer/?uri=github.com/missing-foss/trobar-garmin)
[![Support on Ko-fi](https://img.shields.io/badge/Ko--fi-support-FF5E5B?logo=kofi&logoColor=white)](https://ko-fi.com/missingfoss)

Trobar on your Garmin watch. Bring the bard up the hills!

The Garmin Connect IQ client of [Trobar](https://github.com/missing-foss/trobar-server)
— self-hosted music library sync. An **Audio Content Provider** app: it plugs
into the watch's own native Music player (like the Spotify/Deezer tiles),
supplying pairing, sync, and content — not a bespoke Trobar player screen.

## Status

Pairing, sync, and native playback are implemented. Not yet on the
Connect IQ Store — see [Releasing](#releasing) below for sideloading a signed
build. Supported device: `fenix5plus` only, for now, and the release is
built for it alone. The [Store beta](#store-beta), which only the developer's
own Garmin account can install, is also built for `fr245m`, `fenix7`, `venu3`
and `fenix847mm`, and the tests run on each of them in the simulator, but none
of those is supported until it is reported working on the watch. See the
[open issues](https://github.com/missing-foss/trobar-garmin/issues) for
current progress.

### Requesting another watch model

Own a different Music-capable Garmin watch? Open an issue using the
[**Request watch model support**](https://github.com/missing-foss/trobar-garmin/issues/new?template=watch_model_request.yml)
template — it asks for the exact model/variant, whether it's Music-capable
(onboard music storage; Connect IQ's Audio Content Provider category, which
this app uses, only runs on those), and optionally its Connect IQ device
id, firmware, and screen shape/resolution.

Adding a device id to the manifest is a one-line change, and compiling for
it takes minutes. **Whether you can sideload a test build and report back is the
real unblocker**: the maintainer only owns a fēnix 5 Plus, so a model can
be built blind but shouldn't be called "supported" until someone with that
watch has confirmed pair → sync → playback actually works on it. A request
that includes "I have this watch and can test" is far more likely to get
done than one that doesn't.

## Syncing

Syncing stays with the watch. Trobar's status screen (Music › Music Providers ›
Trobar) shows the pairing, when a sync last succeeded and how many tracks are on
the watch. When you leave it, Garmin offers to sync.

To spare the battery, the setting **Minimum time between syncs** (6 hours by
default, in the Garmin Connect app) applies to every sync, the one you accept
from Garmin's prompt included: a sync within that time of the last good one ends
at once with "Music sync completed". For every sync you start to run, set it to
**None: every chance**.

**No album covers on the fēnix 5 Plus.** Its player shows only a cover the app
hands over as a bitmap resource, and the one way to get one at run time
(`makeImageRequest`) goes through Garmin's servers, which can't reach a Trobar
server on your network. The player also ignores covers embedded in the files.
Both were tested on the watch. So this app fetches no covers. A Trobar server
keeps serving them, for a newer watch once one is supported and tested.

## Build (development)

Requires the [Connect IQ SDK](https://developer.garmin.com/connect-iq/sdk/),
device simulator data for `fenix5plus` (downloading it needs a logged-in
Garmin account — see
[connect-iq-sdk-manager-cli](https://github.com/lindell/connect-iq-sdk-manager-cli)
for a CLI-friendly way to do this), and a throwaway developer key — fine for
a local compile smoke-check, **not** for a build you intend to install and
keep updating (see [Releasing](#releasing)):

```
openssl genrsa -out key.pem 4096
openssl pkcs8 -topk8 -inform PEM -outform DER -in key.pem -out key.der -nocrypt
monkeyc -f monkey.jungle -d fenix5plus -o bin/app.prg -y key.der -w -l 3
```

`dev/verify.sh` runs the full check set locally — compile, unit tests,
version consistency, packaged defaults, gitleaks and REUSE lint. The public CI
runs the source-only subset: everything except the compile and the simulator
tests, which the project's own CI runs for every product in `manifest.xml`.
**Run `dev/verify.sh` before opening a PR** — it is the only way to see those
two before you push.

## Releasing

There's no Connect IQ Store listing yet, so releases are a signed `.prg`
attached to a GitHub Release, sideloaded by copying it into the watch's
`GARMIN/APPS` folder over USB. The images a listing will need are ready in
`store/troubadour/`: the 128 px store icon (full colour, and quantised to
the 64-colour MIP palette) and the 500 px listing image.

**The signing key never changes** — once a release is signed and installed,
only the same key can ever sign an update for that install. It is generated
once, kept local to whoever builds releases, and never held in CI or in a
repository secret. **Back it up before you need it — there is no recovery if
it is lost.**

### Checking a download

Each release's notes carry two lines:

```
Trobar.prg sha256: <64 hex digits>
Signing key fingerprint (SHA-256 of the public key): <64 hex digits>
```

- **The file:** run `sha256sum Trobar.prg` on the file you downloaded. It must
  print the same 64 digits as the first line. If it doesn't, the file isn't the
  one that was released, so don't install it.
- **The key:** the fingerprint must be the same in every release, and must
  match this one, the release key's:

  ```
  7c7dd76b17e5f9caca371519e99f4de54d962af55229a8327f14a45d02af6c3c
  ```

  A different fingerprint means the release was signed with a different key.

These lines say which file and which key the release was built with. They
are not a check of the signature inside the `.prg` itself.

The release side produces both lines with
[`dev/release-checksums.sh`](dev/release-checksums.sh), from the `.prg` and the
signing key's **public** half only:

```
dev/release-checksums.sh Trobar.prg signing-public-key.pem
```

The script takes a PEM public key or certificate. It refuses a private key, and
any DER file, by its first line, before openssl reads it, and writes nothing to
disk. `dev/test-release-checksums.sh` (run by `dev/verify.sh`) checks all of
that against a throwaway key pair.

The software bill of materials (SBOM) for a build comes from
[`dev/sbom.sh`](dev/sbom.sh), run in the same shell right after `monkeyc`:

```
dev/sbom.sh bin/trobar-garmin.prg                  # release manifest
dev/sbom.sh Trobar-beta.iq manifest.beta.xml       # a beta
```

It writes `<asset>.cdx.json` (CycloneDX 1.7) beside the asset: the app at the
manifest's version with the asset's SHA-256, and the Connect IQ SDK at the
version its `monkeyc --version` reports. No SBOM tool reads a Connect IQ
project, so the script writes the file itself. It writes nothing if it can't
read a version, or if any manifest or jungle file declares a barrel: the app
uses none, and a barrel would need its own entry. `dev/test-sbom.sh` (run by
`dev/verify.sh` and CI) checks it with a fake compiler, and the forge's
Connect IQ CI writes an SBOM for every product it compiles.

Building your own signed copy? Generate a key once:

```
openssl genrsa -out key.pem 4096
openssl pkcs8 -topk8 -inform PEM -outform DER -in key.pem -out developer-key.der -nocrypt
rm key.pem
chmod 600 developer-key.der
```

then build with it:

```
monkeyc -f monkey.jungle -d fenix5plus -o bin/trobar-garmin.prg -y developer-key.der -w -l 3
```

**[`VERSION`](VERSION) and `manifest.xml`'s own `version="..."` attribute must
match** — both are metadata only; neither is compiled into a sideloaded
`.prg` (confirmed by testing: building with and without the manifest
attribute produces a byte-identical binary). The manifest attribute is
Connect IQ **Store**-submission metadata; `VERSION` plus the release tag is
the actual source of truth for this sideload-only distribution.
`dev/verify.sh` and CI both check the two agree anyway, so there's exactly
one place version bumps happen — bump both together in the same change,
before tagging, along with `manifest.beta.xml`'s, which the beta guard holds to
the same value.

Building the SDK-dependent parts needs a Garmin-account login — see
[connect-iq-sdk-manager-cli](https://github.com/lindell/connect-iq-sdk-manager-cli)
above. Releases are built and signed locally; no signing key is ever held in
CI, by design — same as `trobar-android`'s APK releases.

### Store beta

A Connect IQ Store **beta** is an upload that only the developer's own Garmin
account can see and install. It needs no Store review, and once installed its
settings can be edited in Garmin Connect, which a sideloaded `.prg` never gets.
Anyone else installs a sideloaded build as above.

**Before a test with logs, check the log file exists.** The app writes its log
to `GARMIN/APPS/LOGS/<the app's .PRG name>.TXT` only if that file is there, and
an update from the Store has removed it once: nothing was logged until it was
created again by hand.

The beta has an app id of its own, fixed for good because the Store binds the
beta's listing to it, so it is built from its own manifest:
`manifest.beta.xml`, named by `beta.jungle`. Both are copies of `manifest.xml`
and `monkey.jungle` that differ only in the app id, the manifest named and the
products: the beta lists every product the release does and may list more.
`dev/check_beta_manifest.py` (run by `dev/verify.sh` and CI) fails on any other
difference, and on a release product the beta doesn't list. Change both copies
together, products aside.

The upload form also needs at least one screen image of the app; [`store/README.md`](store/README.md) says how they are captured.

The Store takes an export package (`.iq`), not a `.prg`:

```
monkeyc -f beta.jungle -e -r -y developer-key.der -o Trobar-beta.iq -w -l 3
```

Sign it with the same key as every other build: the key used for the first
upload is the only one that can ever update that listing. Each upload needs a
higher `version` than the last. Remove a sideloaded Trobar from the watch
before installing the beta, or it shows two Trobar providers. The beta is a
different app, so a pairing held by the sideloaded build doesn't carry over;
pair it again in its settings.

## Documentation

Full docs live on the
[Trobar documentation site](https://missing-foss.org/trobar-server/).

## Support

Trobar for Garmin is free software, like the rest of Trobar. If it's useful on your watch, you can [support Trobar on Ko-fi](https://ko-fi.com/missingfoss).

Support pays for test devices, infrastructure and Claude. Mostly, it buys a good coffee and keeps the motivation going for the next projects.

## License

`GPL-3.0-or-later` — see [LICENSE](LICENSE). Contributions are welcome
under the same license; see [CONTRIBUTING.md](CONTRIBUTING.md).

Contributing a translation? See [Translating Trobar](https://missing-foss.org/trobar-server/project/translations/) — this app's section covers the `monkey.jungle` resource-path gotcha that silently ships English if missed.
