# `run-jig-test`

> Manifest: [run-jig-test/action.yaml][run-jig-test]

This action runs an operator's [jig](https://github.com/stackabletech/jig) suite on a k3d cluster in the runner.
It does the following work:

1. Derive the version of the operator under test from the ref, as `run-integration-test` does, and pass it as `--operator <name>=<version>` unless `jig-args` names that operator.
   A ref without a pull request, or whose pull request image is not published yet, gets `0.0.0-dev`, the build of `main`, and a warning.
2. Install jig, stackablectl, kubectl, helm and k3d, each pinned.
   Resolve which build the operator's tag points to, and verify its cosign signature to read the commit it was built from.
3. Free disk space on the runner and create a k3d cluster with a pinned k3s image.
4. Run `jig run`, which installs the other operators the suite's `jig.yaml` lists.
5. Write the `jig run` arguments and jig's Markdown report as the job summary, and upload the reports, the dump of failed combinations and `run.json` as an artifact.

The repository has to be checked out, with its jig suite in `tests/jig`.
The job needs `pull-requests: read`, because the version of the operator under test comes from the ref's pull request.

## Example

```yaml
name: jig
run-name: jig ${{ inputs.case || 'all' }} [${{ inputs.dispatch_id }}]

on:
  workflow_dispatch:
    inputs:
      case:
        description: The case to run. Empty runs every case.
      preset:
        description: A preset of tests/jig/jig.yaml.
      release:
        description: An SDP release, such as 26.11, whose operator versions jig installs.
      jig_args:
        description: Further jig run flags as a JSON array of strings.
        default: "[]"
      dispatch_id:
        description: An identifier of whoever started the run.

permissions: {}

jobs:
  jig:
    runs-on: ubuntu-latest
    permissions:
      contents: read
      pull-requests: read
    steps:
      - uses: actions/checkout@<sha> # <tag>
        with:
          persist-credentials: false
      - uses: stackabletech/actions/run-jig-test@<sha> # <tag>
        with:
          case: ${{ inputs.case }}
          preset: ${{ inputs.preset }}
          release: ${{ inputs.release }}
          jig-args: ${{ inputs.jig_args }}
          dispatch-id: ${{ inputs.dispatch_id }}
```

`run-name` puts the dispatch id into the run's title, so a run can be found by it without fetching its inputs.

## The artifact

The artifact contains `report.json`, `junit.xml`, `report.md`, the `dump/` of failed combinations, and `run.json`.
`run.json` names the repository, ref, commit, run, dispatch id, `jig run` arguments, exit code and outcome, so a copy of the artifact still says what it is a report of after the run expires.

Its `operator` says which build of the operator under test the run tested, since a tag such as `0.0.0-pr42` is overwritten by every push:

- `image_digest` and `platform_digest`: what the tag pointed to before the run, the index and the runner's platform.
- `source_sha`, `source_ref` and `build_run_url`: the commit, ref and run of the build, read from the image's keyless cosign signature, and only when `signature_verified` is `true`, which means `cosign verify` accepted it as signed by the operator repository's `build.yaml`. For a pull request's build, `source_sha` is the merge commit GitHub built.
- `head_sha`: the build run's head commit, which for a pull request is the commit of its branch. A run whose pull request has moved past it warns that the newest push has not been published yet.
- `ran_image_id` and `ran_resolved_build`: the image the operator's pod ran, as jig read it from the cluster, and whether that is the build resolved before the run. `false` means the tag moved in between.

A field that cannot be determined is `null`, with a warning on the job.
The action runs once per job. A matrix of jobs gives each job its own `artifact-name` starting with `jig-reports`, such as `jig-reports-${{ strategy.job-index }}`.

## Inputs and Outputs

> [!TIP]
> For descriptions of the inputs and outputs, see the complete [run-jig-test] action.

### Inputs

| Input                  | Required (Default) | Description                                                                                                 |
| ---------------------- | ------------------ | ----------------------------------------------------------------------------------------------------------- |
| `case`                 | No                 | The case to run. Empty runs every case                                                                      |
| `preset`               | No                 | A preset of the suite's `jig.yaml`                                                                          |
| `release`              | No                 | An SDP release, eg `26.11`, whose operator versions jig installs. The operator under test keeps its version |
| `jig-args`             | No (`[]`)          | Further `jig run` flags as a JSON array of strings, eg `["--set", "zookeeper_version=3.9.5"]`               |
| `operator-name`        | No                 | The operator under test as stackablectl names it, eg `zookeeper`. Empty derives it from `<name>-operator`   |
| `dispatch-id`          | No                 | An identifier of whoever started the run, echoed into the job summary                                       |
| `artifact-name`        | No (`jig-reports`) | The name of the uploaded artifact, distinct per call when one run calls the action several times           |
| `k3d-agents`           | No (3)             | Agent nodes beside the k3d server. Each node reports the runner's whole CPU and memory                      |
| `jig-version`          | No                 | The jig release to install                                                                                  |
| `jig-sha256`           | No                 | The SHA-256 of the jig binary at `jig-version`. Empty skips the check                                       |
| `k3d-version`          | No                 | The k3d release that creates the cluster                                                                    |
| `k3d-sha256`           | No                 | The SHA-256 of the k3d binary at `k3d-version`. Empty skips the check                                       |
| `k3s-image`            | No                 | The k3s node image, pinned by digest                                                                        |
| `stackablectl-version` | No                 | The stackablectl release jig installs operators with                                                        |
| `stackablectl-sha256`  | No                 | The SHA-256 of the stackablectl binary at `stackablectl-version`. Empty skips the check                     |
| `kubectl-version`      | No                 | The kubectl version. Empty takes the Kubernetes version of `k3s-image`                                      |
| `helm-version`         | No                 | The helm version, for the `helm:` steps of a suite                                                          |

The checksum defaults are those of the x86_64 binaries.

[`build_jig_args.sh`](../.scripts/actions/build_jig_args.sh) lists the flags `jig-args` accepts and checks every value.
The others are refused, so a dispatch cannot write files, send traces, or pick another suite or cluster.

### Outputs

| Output      | Description                                                                                                                 |
| ----------- | --------------------------------------------------------------------------------------------------------------------------- |
| `exit-code` | The exit code of `jig run`                                                                                                  |
| `outcome`   | `pass`, `red`, `refused`, `environment` or `interrupted`, after jig's exit codes 0, 1, 2, 3 and 130, or `unknown` otherwise |

[run-jig-test]: ./action.yaml
