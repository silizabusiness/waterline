# Waterline

Confidential multi-tier revenue recoupment waterfall on **BNB Smart Chain Testnet (chainId 97)** powered by **Zama FHEVM** (`@fhevm/solidity` 0.14.9) and ERC-7984 `cUSDCMock`.

- **Live 1-Click Privacy Inspector:** https://silizabusiness.github.io/waterline/
- **Hackathon Track:** BNB Privacy Hackathon — Zama Confidential Onchain Finance

---

## Why FHE Is Essential Here

Public onchain revenue splitters leak three sensitive commercial facts: total business revenue, investor recoupment terms, and individual collaborator pay disparities.

Shielded pools (mixing/private transfers) cannot solve this because a recoupment waterfall requires **stateful, path-dependent computation across an encrypted threshold**:
- When a revenue deposit `x` arrives while cumulative revenue `C` is below the recoupment threshold `R`, a single deposit can **straddle Tier 1 and Tier 2**:
  - `x1 = FHE.min(x, FHE.select(FHE.ge(C, R), 0, FHE.sub(R, C)))`
  - `x2 = FHE.sub(x, x1)`
- Tier 1 (`70% Funder / 30% Collaborators`) applies to `x1`; Tier 2 (`30% Funder / 70% Collaborators`) applies to `x2`.
- The collaborator pool is split by encrypted basis-point shares, assigning the exact encrypted remainder to the final collaborator for **zero dust loss**.
- Every step runs on Zama FHEVM ciphertexts; Zama ACL enforces who can decrypt each handle.

---

## Check It Yourself

| Open or Run | What You Will See | What You Need |
|---|---|---|
| [Live 1-Click Privacy Inspector](https://silizabusiness.github.io/waterline/) | Live BSC Testnet RPC & Zama Relayer telemetry, 6-role ACL switcher, Period-2 Scoped Auditor isolation, Zero-Figure Milestone proof, and 1-click Tamper Tests | Any browser (no wallet required) |
| `forge test -vv` | **13 / 13** FHEVM tests passing in ~140 ms (straddling deposits, zero dust loss, silent-zero transfer defense, strict ACL isolation, KMS tamper reverts, HCU profile) | Foundry 1.5+ |
| `forge script script/DeployWaterline.s.sol --rpc-url https://bsc-testnet-rpc.publicnode.com` | Clean dry-run simulation against live BSC Testnet (chainId 97) binding to official Zama `cUSDCMock` (`0xbD87...e78`) | Foundry 1.5+ |

---

## Architecture

```
Payer (cUSDCMock)
   │  depositRevenue(dealId, encAmount, inputProof)
   ▼
WaterlineDeal.sol (ZamaMultiChainConfig -> BSC Testnet chainId 97)
   ├── Uses ACTUAL returned handle from IERC7984.confidentialTransferFrom()
   │     (defends against ERC-7984 silent-zero transfers on insufficient balance)
   ├── Step 1: computeWaterfallTier(dealId, periodId)
   │     Splits x = x1 + x2 across encrypted threshold R, updates C & isRecouped, credits Funder
   ├── Step 2: allocateCollaborators(dealId, periodId)
   │     Splits collabPool across encrypted shareBps[i] (exact remainder to last),
   │     publishes publicly decryptable ebool reconciled = (sum == x)
   ├── claim(dealId)
   │     CEI-safe: zeroes encrypted claimable balance before confidentialTransfer
   ├── Zero-Figure Milestone Attestation:
   │     publishRecoupmentStatus(dealId) + verifyRecoupmentStatus(...) via FHE.checkSignatures
   └── Period-Scoped Selective Auditor Disclosure:
         grantPeriodAuditor(dealId, periodId, auditor) -> FHE.allow on ONE period total only
```

---

## Confidentiality Matrix (Who Sees What)

| Role | Recoupment Threshold & Tier BPS | Period Total | Individual Collaborator Share & Payout | Public KMS Proofs (`termsValid`, `reconciled`, `isRecouped`) |
|---|---|---|---|---|
| **Public Observer** | Denied | Denied | Denied | Verifiable (0 amounts leaked) |
| **Funder** | Decrypted | Cumulative + `x1`/`x2` | Own share only (Collaborators denied) | Verifiable |
| **Collaborator `i`** | Denied | Denied | Own share & own payout only (Others denied) | Verifiable |
| **Period-Scoped Auditor** | Denied | **Granted period only** (Other periods denied) | Denied | Verifiable |

---

## HCU & Gas Profile (Measured via `@fhevm/forge`)

Splitting distribution into `computeWaterfallTier` and `allocateCollaborators` cuts peak per-transaction HCU depth from 4.91M (98% of BSC Testnet's 5M limit) to **2.68M (53.6%)**, ensuring multi-period waterfalls never hit `HCUTransactionDepthLimitExceeded`.

| Function | Tx HCU (Limit: 20,000,000) | Max Depth HCU (Limit: 5,000,000) | Avg Gas |
|---|---:|---:|---:|
| `createDeal` (3 collaborators) | 990,288 (4.95%) | 387,032 (7.74%) | 2,195,853 |
| `depositRevenue` | 531,064 (2.66%) | 369,000 (7.38%) | 785,302 |
| `computeWaterfallTier` | 4,172,096 (20.86%) | 2,233,032 (44.66%) | 891,429 |
| `allocateCollaborators` | 4,962,096 (24.81%) | 2,679,032 (53.58%) | 947,080 |
| `claim` | 531,096 (2.66%) | 369,000 (7.38%) | 313,087 |
| `grantPeriodAuditor` | ACL only | ACL only | 110,731 |
| `publishRecoupmentStatus` | ACL only | ACL only | 89,288 |
| `verifyReconciliation` | 0 (KMS ECDSA) | 0 | 26,460 |
| `verifyRecoupmentStatus` | 0 (KMS ECDSA) | 0 | 26,360 |

---

## BSC Testnet Addresses & Deployment Status

- **Network:** BNB Smart Chain Testnet (`chainId = 97`)
- **Official Zama `cUSDCMock` (ERC-7984):** `0xbD875FBC6048461f703691793049Da082CeF9e78`
- **Underlying `USDCMock`:** `0xf468c93b4f9c5fc72698d0674b7c5c61ced124dc`
- **Zama ACL Host:** `0x9Adac873Ae2f737AF011f0778305Cff0B220ac36`
- **Deployer:** `0x5B99Ad394FDCFbbB69692c8743fD3f16aa46A94D`
- **Dry-run verified address (nonce 0):** `0x459B0Ef731F3b14a2C9cf9D7f0136E5a79B24F82` (estimated deploy cost: `0.000401 tBNB`)
- See `deployments/bsc-testnet.json` for full protocol manifest.

---

## Honest Limitations & Mainnet Readiness

1. **Public metadata & wrapping boundary:** Participant wallet addresses, deposit timestamps, period counts, and `USDCMock -> cUSDCMock` wrap amounts remain visible on public explorers. Confidentiality protects all internal waterfall terms, splits, balances, and payout sizes.
2. **Per-deposit upper bound:** `_mulBps` uses `euint64` arithmetic to stay well below Zama's 5M HCU depth limit, supporting single deposits up to `type(uint64).max / 10_000 = 1.844e15` micro-cUSDC (~$1.84B per period).
3. **Collaborator cap:** `MAX_COLLABORATORS = 8` ensures deterministic gas and HCU bounds inside `allocateCollaborators`.
4. **Broadcast:** Dry-run simulation against live BSC Testnet RPC succeeded cleanly; live broadcast requires ~0.0005 tBNB from a captcha-gated BSC Testnet faucet to `0x5B99Ad394FDCFbbB69692c8743fD3f16aa46A94D`.

---

## Run Tests Locally

```bash
forge test -vv
```
