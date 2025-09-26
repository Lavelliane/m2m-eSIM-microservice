# M2M RSP Performance Testbed

This repository contains a self‑contained simulation of the GSMA machine‑to‑machine
Remote SIM Provisioning protocol (RSP) along with tooling to evaluate its
performance under realistic network and hardware constraints.  The goal of
this project is to provide an easy‑to‑deploy reference environment that can
be used to reproduce the experiments described in the accompanying paper and
extend them with your own scenarios.

## Overview

The GSMA RSP protocol allows remote management of embedded SIM (eSIM)
profiles in IoT and industrial deployments.  It comprises a number of
entities (SM‑DP, SM‑SR and eUICC/LPA) and cryptographically protected
messages for initial registration, mutual authentication, profile
preparation, download, installation and activation.  The original
standard relies on TLS with pre‑shared keys (PSK) and symmetric secure
channels (SCP03t) to provide confidentiality and integrity.

Because we do not have access to real eUICC hardware in this testbed,
the protocol is simulated in software.  The simulation faithfully
replicates the high‑level message flows and cryptographic operations of
the specification while remaining entirely self‑contained:

* **SM‑DP** – issues and signs profiles and performs key derivation.
* **SM‑SR** – proxies messages between the eUICC and SM‑DP and enforces
  mutual authentication.
* **eUICC** – registers itself, performs mutual authentication,
  requests profiles and installs them.

Each component is implemented as a Python service using the
[`FastAPI`](https://fastapi.tiangolo.com/) framework for HTTP
communication.  The cryptographic operations (Diffie–Hellman key
exchange, pre‑shared key derivation, HKDF, simple stream cipher and
HMAC) are implemented in pure Python to avoid external dependencies.
Though not production grade, the cryptography mirrors the structure of
TLS‑PSK and SCP03t sufficiently to produce comparable CPU and memory
loads.

## Repository Layout

```
m2m_rsp_sim/
│ README.md              # This file
│ requirements.txt       # Python dependencies (already installed in this environment)
│ docker-compose.yml     # Quick local deployment for development
│ kubernetes.yaml        # Example Kubernetes manifests (Deployments & Services)
│ netem-profiles/        # Example traffic control profiles for NB‑IoT and LTE
│ scripts/
│   run_suite.sh         # Orchestrate full experiment suite
│   collect_metrics.py   # Aggregate Prometheus metrics to CSV
│ desktop_app.py         # Simple Tkinter GUI for running experiments
│ app/
│   common/
│     crypto.py          # Cryptographic primitives (DH, HKDF, stream cipher, HMAC)
│     models.py          # Pydantic models for API messages
│     config.py          # Protocol and environment configuration
│   sm_dp/main.py        # SM‑DP service implementation
│   sm_sr/main.py        # SM‑SR service implementation
│   euicc/main.py        # eUICC service implementation
│   utils.py             # Helper functions (timing, metrics, logging)
│ workloads/
│   k6/
│     m2m_full.js        # K6 scenario simulating the complete RSP transaction
│ configs/
│   tls_psk.yaml         # Example PSK configuration for the services
│   tls_dhe.yaml         # Example ECDH configuration for the services
│   scp03t.yaml          # Example SCP03t configuration
```

### `app/common/crypto.py`

Contains pure‑Python implementations of the cryptographic operations used
in the simulated protocol:

* **Diffie–Hellman key exchange** using the 2048‑bit MODP group from
  RFC 3526.  This approximates the PFS provided by TLS 1.3 with ECDHE.
* **Pre‑shared key handshake** deriving a `master_secret` from a
  shared PSK and fresh client/server nonces, emulating TLS‑PSK.
* **HKDF** expansion to derive multiple session keys (encryption,
  authentication and DEK) from the master secret.
* **Stream cipher** based on SHA‑256 in counter mode.  Each block of
  plaintext is XORed with `SHA256(key || counter)` to generate
  pseudorandom output.  This avoids the need for native AES libraries
  while still incurring significant CPU cost per byte processed.
* **HMAC** using SHA‑256 for message authentication, analogous to
  CMAC in the real SCP03t specification.

### `app/sm_dp/main.py`, `app/sm_sr/main.py`, `app/euicc/main.py`

Each service exposes a REST API implementing the RSP flows.  The
services keep no persistent state; everything lives in memory to
simplify deployment.  The flows are fully asynchronous, and timing
information is exported as [Prometheus](https://prometheus.io/)
histograms via the `/metrics` endpoint.  The major endpoints include:

* `POST /register_euicc` – eUICC informs the SM‑DP of its existence
  and obtains a temporary identifier.
* `POST /es3` – eUICC and SM‑SR perform the PSK or DH handshake and
  derive shared session keys.
* `POST /es5` – SM‑SR authenticates to the SM‑DP and obtains a
  profile.
* `POST /es8` – eUICC downloads the profile over the SCP03t channel.
* `POST /activate` – eUICC activates the new profile and can later
  switch back and forth.

### `docker-compose.yml`

Provides a quick way to spin up the three services and a Prometheus
instance for local development.  Each service exposes its API on
`localhost` ports and exports metrics on a separate port.  The
`prometheus.yml` configuration scrapes these metrics and stores them
for later analysis.

### `kubernetes.yaml`

A set of Kubernetes `Deployment` and `Service` resources for the
services, along with a `ConfigMap` for tunable parameters (e.g.
maximum concurrent requests, key sizes and whether to use PFS).  These
manifests are intended as a starting point; in a real cluster you
would run a separate Prometheus stack and use `tc netem` outside of
Kubernetes to introduce latency, jitter and loss.

### `workloads/k6/m2m_full.js`

A [k6](https://k6.io/) load test scenario covering the entire RSP
transaction.  The virtual user registers, establishes a secure
session, downloads a profile, activates it and optionally toggles
between profiles.  The script records per‑phase latencies and can
inject replay attacks and bursty loads to emulate resource exhaustion.

### `scripts/run_suite.sh`

This legacy helper runs a matrix of experiments across different
cryptographic variants and network conditions.  It spins up the
services using `docker-compose`, applies optional `tc netem` profiles
and executes the k6 workload.  The script is retained for
backwards compatibility but has been superseded by the more flexible
`test_runner.sh` and `setup_tests.sh` orchestrators described below.

### `scripts/test_runner.sh`

The primary orchestrator for individual experiments.  This script
supports fine‑grained control over the experiment parameters:

* `--variant psk|dhe` selects the cryptographic handshake (TLS‑PSK vs
  TLS‑PFS using ECDHE).  The appropriate environment variables are
  passed to the services to enable or disable forward secrecy.
* `--profile none|nb-iot|lte` specifies which `tc netem` profile to
  apply on the host interface.  Profiles are defined in
  `netem-profiles/nb-iot.sh` and `netem-profiles/lte.sh`.
* `--hardware A|B|C|D` chooses a hardware profile by setting CPU and
  memory limits for the SM‑DP, SM‑SR and eUICC containers.  Profiles
  emulate constrained IoT devices (A), embedded gateways (B), edge
  servers (C) and cloud deployments (D).
* `--vus N` and `--duration D` control the k6 virtual user count and
  test duration.

`test_runner.sh` writes the k6 output and aggregated Prometheus
metrics into the `data/` directory using a consistent naming
convention (`k6_<variant>_<profile>_<hardware>.json` and
`metrics_<variant>_<profile>_<hardware>.csv`).

### `scripts/setup_tests.sh`

For convenience the repository includes `setup_tests.sh`, a wrapper
around `test_runner.sh`.  Invoke it with `--quick` to run a single
sanity check (TLS‑PSK, no network emulation, hardware profile C,
10 virtual users for 30 seconds).  Without arguments it executes the
full experiment matrix across all variants (`psk`, `dhe`), network
profiles (`none`, `nb-iot`, `lte`) and hardware profiles (A–D) with
a default workload.  Each invocation calls `test_runner.sh` under the
hood and stores the results in the `data/` directory.

### Desktop GUI (`desktop_app.py`)

To simplify experimentation without relying on a web server, the
repository includes a lightweight desktop application written with
Tkinter.  This GUI runs locally on your machine and provides dropdowns
for cryptographic variants, network profiles, hardware profiles, as
well as inputs for the number of virtual users and test duration.
When you press **Run Test**, the application invokes the underlying
`test_runner.sh` script with your selected parameters, streams
its output into the window and writes the k6 summary and aggregated
Prometheus metrics to the `data/` directory.

To use the desktop GUI:

```sh
cd m2m_rsp_sim
python3 desktop_app.py
```

The GUI presents dropdowns for the cryptographic variant, network
profile and hardware profile, along with fields for the number of
virtual users and test duration.  Two checkboxes control whether the
experiment should **skip starting the services** (assuming you have
already run `docker compose up --build` in another terminal) and
whether to **leave the services running after the test**.  These
options default to enabled so that the typical workflow of bringing up
the stack once and then running repeated tests from the GUI does not
tear down your containers or modify their state.

Select your desired parameters and click **Run Test**.  The output
of the test (including logs from k6 and the orchestrator) will appear
in the lower portion of the window.  When finished, the GUI will
report the names of the result files (e.g., `k6_psk_none_A.json`,
`metrics_phase_psk_none_A.csv` and `metrics_service_psk_none_A.csv`)
saved in the `data/` folder.  You can run multiple experiments in
sequence; each will generate uniquely named files based on the
selected parameters.  While the tests are running you can visit
`http://localhost:9090` in a browser to query Prometheus and view
metrics in real time.

**Note:** If you choose the `nb-iot` or `lte` network profiles,
the script requires sufficient privileges to apply traffic control
settings via `tc netem`.  On Linux you may need to run the entire
stack (including `docker compose up`, `test_runner.sh` and the GUI)
with `sudo` in order for network shaping to take effect.

### Metrics and KPIs

Each experiment produces multiple CSV files in the `data/` directory
that capture a rich set of metrics for analysis:

* **Phase metrics** (`metrics_phase_<variant>_<profile>_<hardware>.csv`) –
  One row per service and protocol phase (register, es3, es5, es8,
  activate).  Columns include:
  - `count` – total number of invocations for the phase
  - `success` / `error` – how many succeeded vs. failed
  - `p50_seconds`, `p95_seconds`, `p99_seconds` – approximate latency
    quantiles derived from the Prometheus histograms
  - `total_seconds` and `avg_seconds` – cumulative and mean latencies

* **Service metrics** (`metrics_service_<variant>_<profile>_<hardware>.csv`) –
  One row per service (sm_dp, sm_sr, euicc) aggregating resource
  consumption across the entire experiment.  Columns include:
  - `cpu_seconds` – total CPU time consumed by the process
  - `memory_bytes` – resident set size (RSS) in bytes
  - `energy_joules` – energy proxy computed as CPU seconds × TDP
  - `profiles_success` – number of profiles successfully activated
  - `cpu_per_profile_seconds` – CPU seconds per successful profile
  - `energy_per_profile_joules` – energy proxy per profile
  - `throughput_profiles_per_sec` – approximate throughput (profiles/sec)
  - `waste` – fraction of profiles dropped due to errors (activate failures)

By loading these CSVs into your data analysis environment (e.g.
pandas, R, Jupyter), you can build the visualisations requested by
reviewers:

* **Latency CDFs** – Use the `p50`, `p95` and `p99` columns from the
  phase metrics to plot cumulative distribution functions for each
  phase across different network and hardware profiles.
* **Scalability curves** – Use the service metrics to plot
  `throughput_profiles_per_sec` vs. CPU limits (A–D) or vs. the
  number of virtual users.
* **Cost curves** – Plot `cpu_per_profile_seconds` (or
  `energy_per_profile_joules`) against loss rates induced by different
  network profiles.
* **Waterfall breakdowns** – Use `avg_seconds` from the phase metrics
  to build stacked bar charts showing how total profile provisioning
  time is divided among ES3, ES5, ES8 and activation.
* **Attack vs. normal** – Compare runs with replay attacks enabled
  (via the k6 scenario) against normal runs by comparing the
  `waste` and `error` columns.

These files provide a comprehensive starting point for exploratory
data analysis (EDA) and for producing the figures described in the
reviewers’ feedback.

### `scripts/collect_metrics.py`

Aggregates the Prometheus metrics into CSV files with summary
statistics (p50, p95, p99) for each phase of the RSP flow.  You
can post‑process these results in Jupyter notebooks or with
pandas/matplotlib to produce the figures found in the paper.

## Usage

The following instructions assume you have a working Docker engine.  You
can deploy the services either via Docker Compose on your local
machine or on Kubernetes.  A Tkinter‑based desktop GUI is provided for
convenience.

### Running the services

To start the SM‑DP, SM‑SR, eUICC and Prometheus services locally
with Docker Compose:

```sh
git clone <this repository>
cd m2m_rsp_sim
docker compose up --build
```

This will launch all three protocol services on `localhost` ports
8001–8003 and Prometheus on port 9090.  You can verify they are
running by visiting `http://localhost:8001/metrics` in your browser.

### Using the desktop GUI

From within the `m2m_rsp_sim` directory, run the Tkinter GUI:

```sh
python3 desktop_app.py
```

The GUI presents dropdowns for the cryptographic variant (`psk` or
`dhe`), network profile (`none`, `nb‑iot`, or `lte`), hardware
profile (`A`, `B`, `C` or `D`), and fields for the number of virtual
users and the test duration.  After you click **Run Test**, the
application invokes `scripts/test_runner.sh` with your selections.
All output from k6 and the orchestrator appears in the lower pane of
the window.  When the test finishes the GUI will display the names of
the result files saved in the `data/` directory (e.g.
`metrics_psk_none_A.csv` and `k6_psk_none_A.json`).

Note that network emulation profiles (`nb‑iot` or `lte`) require
`tc` to be run with sufficient privileges.  If you select these
profiles but do not have sudo access, the test will fail to apply
network shaping.

### Command‑line runners

If you prefer the command line, you can still use the provided
orchestrator scripts without the GUI.  A quick sanity test can be
launched with:

```sh
cd m2m_rsp_sim
scripts/setup_tests.sh --quick
```

This runs a single experiment using TLS‑PSK, no network emulation,
hardware profile C, 10 virtual users and a duration of 30 seconds.
The results are stored under `data/`.

To execute the full experiment matrix across both cryptographic
variants, all network profiles and all hardware profiles:

```sh
cd m2m_rsp_sim
scripts/setup_tests.sh
```

You can also run the underlying `test_runner.sh` directly with custom
arguments; run `scripts/test_runner.sh --help` for usage.

### Manual k6 and metrics collection

Advanced users can run k6 manually and aggregate metrics themselves:

```sh
# Start services in one terminal
docker compose up --build

# In another terminal, run the k6 script and write a summary
docker run --rm --network=host \
  -v $(pwd)/workloads:/workloads -v $(pwd)/data:/data \
  -e EUICC_URL=http://localhost:8003 \
  grafana/k6 run --summary-export /data/results.json /workloads/k6/m2m_full.js

# Aggregate Prometheus metrics into CSV
python3 scripts/collect_metrics.py --output data/metrics.csv
```

### Kubernetes deployment

To deploy on Kubernetes, apply the `kubernetes.yaml` file in this
repository.  You will need to supply your own Prometheus/Grafana
stack and netem scripts to collect metrics and introduce network
delays.  See the comments in `kubernetes.yaml` for further guidance.

## Contributing

This repository is designed as a starting point for researchers and
engineers investigating the security and performance of GSMA RSP.  If
you discover bugs or have suggestions for improvement, feel free to
open issues or pull requests.