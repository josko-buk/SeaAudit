# SeaAudit

Oracle-verified on-chain records for seafood freshness and sustainable catch compliance. SeaAudit enables real-time auditability of seafood supply chain data by anchoring catch records, oracle attestations, species quota enforcement, and compliance audit trails to the Stacks blockchain.

---

## Features

- **Fisher and vessel registration** — Fishers register with vessel ID and license number before submitting catches.
- **Catch submission with quota enforcement** — Each catch is recorded on-chain with species, weight, location, gear type, and season. Catches are automatically checked against configurable species quotas.
- **Batch management** — Catches are grouped into batches for streamlined oracle review. Batches progress through open, closed, and disputed states.
- **Oracle attestation** — Registered trusted oracles attest to batch freshness and compliance scores. A configurable minimum of two attestations is required before a batch is considered fully audited.
- **Freshness expiry** — Catches older than approximately 7 days (1008 blocks) cannot be added to a batch.
- **Dispute workflow** — Fishers or the contract owner can raise disputes on batches. The contract owner resolves disputes and sets a final compliance status.
- **Compliance override** — The contract owner can intervene with a regulatory compliance override on any batch, with a mandatory reason recorded on-chain.
- **Immutable audit trail** — Every status transition, attestation, dispute, and override is written to an append-only audit record map keyed by a monotonically incrementing audit ID.
- **Quota utilization reporting** — Read-only functions expose remaining quota per species per season in real time.

---

## Contract Functions

### Oracle Management

Only the contract owner may call these functions.

| Function | Parameters | Purpose |
|---|---|---|
| `register-oracle` | `oracle: principal`, `name: string-ascii 64` | Register a new trusted oracle. |
| `deactivate-oracle` | `oracle: principal` | Mark an oracle as inactive, preventing further attestations. |
| `reactivate-oracle` | `oracle: principal` | Restore an inactive oracle to active status. |

---

### Fisher Registration

| Function | Parameters | Purpose |
|---|---|---|
| `register-fisher` | `name: string-ascii 64`, `vessel-id: string-ascii 32`, `license-number: string-ascii 32` | Register the calling principal as a fisher with vessel and license details. |
| `update-fisher-vessel` | `vessel-id: string-ascii 32`, `license-number: string-ascii 32` | Update the vessel ID and license number for the calling fisher. |

---

### Quota Management

Only the contract owner may call these functions.

| Function | Parameters | Purpose |
|---|---|---|
| `set-species-quota` | `species-code: string-ascii 16`, `season-id: uint`, `max-weight-kg: uint` | Define or overwrite the maximum allowable catch weight for a species in a given season. |
| `deactivate-quota` | `species-code: string-ascii 16`, `season-id: uint` | Deactivate a quota entry, blocking further catches against it. |

---

### Catch Submission

| Function | Parameters | Purpose |
|---|---|---|
| `submit-catch` | `species-code: string-ascii 16`, `catch-weight-kg: uint`, `catch-location: string-ascii 64`, `season-id: uint`, `gear-type: string-ascii 32`, `notes: string-ascii 128` | Record a new catch on-chain. Enforces active quota limits if a quota exists for the species and season. Returns the assigned `catch-id`. |

---

### Batch Management

| Function | Parameters | Purpose |
|---|---|---|
| `create-batch` | _(none)_ | Create a new open batch owned by the calling fisher. Returns the assigned `batch-id`. |
| `add-catch-to-batch` | `batch-id: uint`, `catch-id: uint` | Associate a catch with an open batch. Both the catch and the batch must belong to the caller. The catch must not be expired. |
| `close-batch` | `batch-id: uint` | Close an open batch and submit it for oracle review. Writes an audit record. |

---

### Oracle Attestation

| Function | Parameters | Purpose |
|---|---|---|
| `attest-batch` | `batch-id: uint`, `freshness-score: uint`, `compliance-score: uint`, `passed: bool`, `notes: string-ascii 128` | Submit an oracle attestation on a closed batch. Each oracle may attest only once per batch. Updates batch freshness and compliance status. Returns the audit ID and updated attestation count. |

---

### Dispute Management

| Function | Parameters | Purpose |
|---|---|---|
| `raise-dispute` | `batch-id: uint`, `reason: string-ascii 128` | Open a dispute on a batch. Callable by the batch owner or the contract owner. Sets batch status to disputed. |
| `resolve-dispute` | `batch-id: uint`, `resolution: string-ascii 128`, `new-compliance-status: uint` | Resolve an open dispute. Contract owner only. Sets a final compliance status and re-closes the batch. |

---

### Compliance Override

| Function | Parameters | Purpose |
|---|---|---|
| `override-compliance-status` | `batch-id: uint`, `new-status: uint`, `reason: string-ascii 128` | Directly set the compliance status of any batch. Contract owner only. Writes an audit record. |

---

### Read-Only Functions

| Function | Parameters | Returns |
|---|---|---|
| `get-catch` | `catch-id: uint` | Full catch record or `none`. |
| `get-batch` | `batch-id: uint` | Full batch record or `none`. |
| `get-oracle` | `oracle: principal` | Oracle record or `none`. |
| `get-fisher` | `fisher: principal` | Fisher record or `none`. |
| `get-oracle-attestation` | `batch-id: uint`, `oracle: principal` | Attestation record or `none`. |
| `get-audit-record` | `audit-id: uint` | Audit record or `none`. |
| `get-species-quota` | `species-code: string-ascii 16`, `season-id: uint` | Quota record or `none`. |
| `get-dispute` | `batch-id: uint` | Dispute record or `none`. |
| `is-catch-in-batch` | `batch-id: uint`, `catch-id: uint` | `true` if the catch belongs to the batch, otherwise `false`. |
| `get-contract-stats` | _(none)_ | Aggregate counters: total batches, catches, audits, and next available IDs. |
| `get-fisher-catch-count` | `fisher: principal` | Total catch count for a fisher. |
| `batch-has-enough-attestations` | `batch-id: uint` | `true` if attestation count meets the minimum threshold (2). |
| `is-catch-fresh` | `catch-id: uint` | `true` if the catch is within the 1008-block freshness window. |
| `get-quota-utilization` | `species-code: string-ascii 16`, `season-id: uint` | Max weight, caught weight, remaining weight, and active flag for the quota. |
| `batch-compliance-summary` | `batch-id: uint` | Aggregated compliance view of a batch including attestation count, fully-attested flag, and weight totals. |

---

## Status Codes

### Freshness

| Constant | Value | Meaning |
|---|---|---|
| `FRESHNESS-EXCELLENT` | `1` | Peak freshness |
| `FRESHNESS-GOOD` | `2` | Good quality |
| `FRESHNESS-FAIR` | `3` | Acceptable |
| `FRESHNESS-POOR` | `4` | Degraded |
| `FRESHNESS-SPOILED` | `5` | Spoiled |

### Compliance

| Constant | Value | Meaning |
|---|---|---|
| `COMPLIANCE-VERIFIED` | `1` | Fully verified |
| `COMPLIANCE-PENDING` | `2` | Awaiting review |
| `COMPLIANCE-FLAGGED` | `3` | Flagged for inspection |
| `COMPLIANCE-REJECTED` | `4` | Non-compliant |

### Batch

| Constant | Value | Meaning |
|---|---|---|
| `BATCH-OPEN` | `1` | Accepting catches |
| `BATCH-CLOSED` | `2` | Submitted for oracle review |
| `BATCH-DISPUTED` | `3` | Under dispute |

---

## Error Codes

| Constant | Code | Cause |
|---|---|---|
| `ERR-NOT-AUTHORIZED` | `u100` | Caller lacks permission. |
| `ERR-NOT-FOUND` | `u101` | Record does not exist. |
| `ERR-ALREADY-EXISTS` | `u102` | Record already exists. |
| `ERR-INVALID-PARAMS` | `u103` | One or more parameters are invalid. |
| `ERR-ORACLE-NOT-REGISTERED` | `u104` | Oracle is not registered or is inactive. |
| `ERR-CATCH-EXPIRED` | `u105` | Catch exceeds the 1008-block freshness window. |
| `ERR-BATCH-CLOSED` | `u106` | Operation requires an open batch. |
| `ERR-INSUFFICIENT-ORACLES` | `u107` | Not enough oracle attestations. |
| `ERR-ALREADY-ATTESTED` | `u108` | Oracle has already attested this batch. |
| `ERR-QUOTA-EXCEEDED` | `u109` | Catch weight would exceed the species quota. |
| `ERR-INVALID-STATUS` | `u110` | Status transition is not permitted. |

---

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) v2 or later
- [Node.js](https://nodejs.org/) 18 or later (optional, for testing scripts)

### Setup

1. Clone the repository.

```bash
git clone https://github.com/your-org/seaaudit.git
cd seaaudit
```

2. Install Clarinet if not already installed.

```bash
brew install clarinet
```

Or via the official installer:

```bash
curl -fsSL https://sh.clarinet.dev | sh
```

3. Verify the project structure is valid.

```bash
clarinet check
```

4. Run the test suite.

```bash
clarinet test
```

---

## Deployment

### Local Devnet

Start a local Stacks devnet with Clarinet:

```bash
clarinet devnet start
```

The contract will be deployed automatically to the devnet based on the configuration in `Clarinet.toml`.

### Testnet

1. Configure your deployer wallet in `settings/Testnet.toml` with a funded STX address.

2. Deploy to testnet:

```bash
clarinet deployments apply --testnet
```

3. Confirm deployment by looking up the contract on the [Hiro Explorer (testnet)](https://explorer.hiro.so/?chain=testnet).

### Mainnet

1. Configure your deployer wallet in `settings/Mainnet.toml`. Ensure the address holds sufficient STX to cover deployment fees.

2. Generate and review the deployment plan:

```bash
clarinet deployments generate --mainnet
```

3. Apply the deployment:

```bash
clarinet deployments apply --mainnet
```

4. Confirm deployment on the [Hiro Explorer (mainnet)](https://explorer.hiro.so/).

---

## Post-Deployment Setup

After deploying, the contract owner must perform initial configuration before fishers can begin submitting catches.

1. Register at least two oracle principals using `register-oracle`.
2. Set species quotas for the current season using `set-species-quota`.
3. Fishers self-register by calling `register-fisher` from their own wallets.
4. Fishers submit catches with `submit-catch`, group them into batches with `create-batch` and `add-catch-to-batch`, then close the batch with `close-batch`.
5. Registered oracles call `attest-batch` to record freshness and compliance scores.

---

## License

MIT