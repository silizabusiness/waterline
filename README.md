<p align="center"><img src="media/readme-hero.jpg" alt="Waterline live inspector: confidential revenue recoupment waterfall on Zama FHEVM" width="100%"></p>

<p align="center"><strong>A confidential multi-tier revenue recoupment waterfall: encrypted deposits split across recoupment tiers on Zama FHEVM.</strong></p>

<p align="center">
  <a href="https://silizabusiness.github.io/waterline/"><img src="https://img.shields.io/badge/Live_demo-0ea5e9?style=for-the-badge" alt="Live demo"></a>
  <a href="https://github.com/silizabusiness/waterline/releases/download/v1.0.0/waterline-demo.mp4"><img src="https://img.shields.io/badge/Video-Watch_demo_MP4-e11d48?style=for-the-badge" alt="Demo video"></a>
  <a href="https://testnet.bscscan.com/address/0x459B0Ef731F3b14a2C9cf9D7f0136E5a79B24F82"><img src="https://img.shields.io/badge/WaterlineDeal-f0b90b?style=for-the-badge" alt="WaterlineDeal"></a>
</p>

**Demo video:** [https://github.com/silizabusiness/waterline/releases/download/v1.0.0/waterline-demo.mp4](https://github.com/silizabusiness/waterline/releases/download/v1.0.0/waterline-demo.mp4)

### Verify in 30 seconds

| # | Check | Open | What you should see |
|---|---|---|---|
| 1 | Live privacy inspector | [silizabusiness.github.io/waterline](https://silizabusiness.github.io/waterline/) | Live BSC Testnet RPC and Zama relayer status, the role ACL switcher, period-scoped auditor isolation and tamper tests, no wallet required |
| 2 | WaterlineDeal on BSC Testnet | [0x459B…4F82](https://testnet.bscscan.com/address/0x459B0Ef731F3b14a2C9cf9D7f0136E5a79B24F82) | The live confidential waterfall contract |
| 3 | Deploy transaction | [tx 0x4efc…6693](https://testnet.bscscan.com/tx/0x4efc368a69287b4d00bea4417a943d752058df3851c996a4073a3be69a316693) | The successful deployment (block 150,962,080) |
| 4 | Encrypted revenue deposit | [tx 0x395e…e383](https://testnet.bscscan.com/tx/0x395e5c32bf8ddfe0f1e58bd9ece8ff71bdb26079068f96e4863118471a76e383) | `depositRevenue(1, enc 400 cUSDC)` into period 1 |
| 5 | Waterfall tier computation | [tx 0xcf79…55a2](https://testnet.bscscan.com/tx/0xcf79ceab693848ac02ddcb2163038a80ff37fb3ee88dd7ebad826fcfcc7755a2) | `computeWaterfallTier(1, 1)` over encrypted thresholds |
| 6 | Deployment record | [deployments/bsc-testnet.json](https://github.com/silizabusiness/waterline/blob/main/deployments/bsc-testnet.json) | Addresses, bytecode check and every confirmed transaction |

---

# Waterline

![Waterline](docs/profile/waterline-banner.png)

[![BNB Testnet](https://img.shields.io/badge/BNB_Testnet-Chain_97-f0b90b?style=flat-square)](https://testnet.bscscan.com/address/0x459B0Ef731F3b14a2C9cf9D7f0136E5a79B24F82)
[![Tests](https://img.shields.io/badge/forge_tests-13%2F13_passing-2dd4bf?style=flat-square)](#run-tests-locally)
[![Live Demo](https://img.shields.io/badge/Live_Demo-GitHub_Pages-38bdf8?style=flat-square)](https://silizabusiness.github.io/waterline/)

![Waterline live inspector](docs/profile/waterline-screen-1.png)

![Waterline KMS proof and tamper test](docs/profile/waterline-screen-2.png)

Confidential multi-tier revenue recoupment waterfall on **BNB Smart Chain Testnet (chainId 97)** powered by **Zama FHEVM** (`@fhevm/solidity` 0.14.9) and ERC-7984 `cUSDCMock`.

- **Live 1-Click Privacy Inspector:** https://silizabusiness.github.io/waterline/
- **Hackathon Track:** BNB Privacy Hackathon — Zama Confidential Onchain Finance
- **Demo Video (79 s, narrated, 720p):** [waterline-demo.mp4 (GitHub Release v1.0.0)](https://github.com/silizabusiness/waterline/releases/download/v1.0.0/waterline-demo.mp4)
- **Pitch Deck (PDF):** [`docs/profile/waterline-pitch-deck.pdf`](docs/profile/waterline-pitch-deck.pdf)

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
| Live contract on BscScan Testnet | [`WaterlineDeal` @ `0x459B0Ef731F3b14a2C9cf9D7f0136E5a79B24F82`](https://testnet.bscscan.com/address/0x459B0Ef731F3b14a2C9cf9D7f0136E5a79B24F82) with deal #1 created, funded with confidential cUSDC, distributed, auditor-scoped and milestone-published | Any browser |
| `forge test -vv` | **13 / 13** FHEVM tests passing (`isolate = true` enforces real EIP-1153 per-tx HCU boundaries; covers straddling tiers, zero-dust remainder, silent-zero transfer defense, strict ACL isolation, period-scoped auditor, KMS reconciliation & zero-figure milestone tamper reverts, and HCU profile) | Foundry 1.5+ |
| `deployments/bsc-testnet.json` | Live deployment address, block, bytecode check and every confirmed BSC Testnet tx hash with BscScan links | Any editor |

---

## 60-Second Judge Path

1. Open the [live Privacy Inspector](https://silizabusiness.github.io/waterline/). The status pills confirm BSC Testnet (chainId 97), the official cUSDCMock bytecode, and the Zama relayer.
2. In **Live Onchain Deployment**, confirm deal #1 is read live with eth_call / eth_getCode: one period, tier computed, distributed, milestone published.
3. Switch roles: **Funder**, **Collaborator A**, then **Period-2 Scoped Auditor**. The illustrative 3-period walkthrough shows each role seeing only the handles its Zama ACL allows. It is labeled separately from the live one-period deal.
4. Click **Verify Period 1 KMS Proof On-Chain**. The page replays the real Zama KMS public-decryption proof with eth_call against the deployed contract; FHE.checkSignatures accepts it without revealing amounts.
5. Click **Tamper Test (Flip 1 Byte)**. The same proof with one bit changed reverts on chain with ECDSAInvalidSignature().
6. Move the straddle slider across the encrypted threshold to see x = x1 + x2 with zero dust.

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

## BSC Testnet Addresses & Live Deployment

- **Network:** BNB Smart Chain Testnet (`chainId = 97`)
- **`WaterlineDeal` (LIVE):** [`0x459B0Ef731F3b14a2C9cf9D7f0136E5a79B24F82`](https://testnet.bscscan.com/address/0x459B0Ef731F3b14a2C9cf9D7f0136E5a79B24F82) — deployed in block `150,962,080`
- **Runtime bytecode:** 13,635 bytes onchain, identical to the local build except the 5 immutable slots, which hold the official `cUSDCMock` address
- **Official Zama `cUSDCMock` (ERC-7984):** `0xbD875FBC6048461f703691793049Da082CeF9e78`
- **Underlying `USDCMock`:** `0xf468c93b4f9c5fc72698d0674b7c5c61ced124dc`
- **Zama ACL Host:** `0x9Adac873Ae2f737AF011f0778305Cff0B220ac36`
- **Deployer:** `0x5B99Ad394FDCFbbB69692c8743fD3f16aa46A94D`

### Confirmed live transactions (all status success, legacy 0.11 gwei)

| # | Step | Block | Gas used | Tx |
|---|---|---:|---:|---|
| 1 | Deploy `WaterlineDeal` | 150,962,080 | 3,087,775 | [`0x4efc368a…1693`](https://testnet.bscscan.com/tx/0x4efc368a69287b4d00bea4417a943d752058df3851c996a4073a3be69a316693) |
| 2 | `USDCMock.mint` 1,000 USDCMock | 150,962,136 | 52,575 | [`0xbf549a55…9d6b`](https://testnet.bscscan.com/tx/0xbf549a55554fc95463a5280f7abe7015845510dff2b8609669f4f10319839d6b) |
| 3 | `USDCMock.approve(cUSDCMock)` | 150,962,141 | 46,892 | [`0x80aaa7b3…59ab`](https://testnet.bscscan.com/tx/0x80aaa7b3164a1d0c9db00166b31af25799da52ba313aa7ec6c5ff990e31259ab) |
| 4 | `cUSDCMock.wrap` 500 → confidential cUSDC | 150,962,154 | 384,561 | [`0xf56beb25…67b6`](https://testnet.bscscan.com/tx/0xf56beb250b3de505f0fbc1c6b2f4f032aa4b5392de8896e8fa310a9beeac67b6) |
| 5 | `createDeal` deal #1 (relayer-encrypted threshold, tier bps, 2 shares) | 150,962,260 | 1,776,810 | [`0xb94b3db0…d396`](https://testnet.bscscan.com/tx/0xb94b3db082de83d6d2e77bc7bd3e2759196291763ff0e668830f932ea38dd396) |
| 6 | `cUSDCMock.setOperator(WaterlineDeal)` | 150,962,313 | 51,210 | [`0x5495235a…7158`](https://testnet.bscscan.com/tx/0x5495235a11e315617e55c555ef8fcfb3ee6c594e148fb411d87fe74a9d0e7158) |
| 7 | `depositRevenue(1, enc 400 cUSDC)` → period 1 | 150,962,326 | 741,684 | [`0x395e5c32…e383`](https://testnet.bscscan.com/tx/0x395e5c32bf8ddfe0f1e58bd9ece8ff71bdb26079068f96e4863118471a76e383) |
| 8 | `computeWaterfallTier(1, 1)` | 150,962,339 | 931,776 | [`0xcf79ceab…55a2`](https://testnet.bscscan.com/tx/0xcf79ceab693848ac02ddcb2163038a80ff37fb3ee88dd7ebad826fcfcc7755a2) |
| 9 | `allocateCollaborators(1, 1)` | 150,962,353 | 672,108 | [`0x58a4cead…1ebd`](https://testnet.bscscan.com/tx/0x58a4cead3000b6ba25d117e29f1703f5fd9bcd7df668e93992c586706b861ebd) |
| 10 | `grantPeriodAuditor(1, 1, 0x…A0d2)` | 150,962,369 | 107,283 | [`0xfbe71f0c…3bc`](https://testnet.bscscan.com/tx/0xfbe71f0c36bd8edc31d0331a96219b29e08d6bd99766598d3e70ba153f0c23bc) |
| 11 | `publishRecoupmentStatus(1)` | 150,962,374 | 86,061 | [`0x683a424c…a57b`](https://testnet.bscscan.com/tx/0x683a424c9e1172e07be838eca5119548d2e7da41e3d3399a6befde58a4e1a57b) |

Live state read back from chain: `dealCount() = 1`, deal #1 "Aurora Records - Album royalties waterfall", `periodCount = 1`, period 1 `tierComputed = true`, `distributed = true`, `recoupmentPublished = true`, period-scoped auditor granted for period 1 only. The GitHub Pages app reads these values live via `eth_call`.

---

## Honest Limitations & Mainnet Readiness

1. **Public metadata & wrapping boundary:** Participant wallet addresses, deposit timestamps, period counts, and `USDCMock -> cUSDCMock` wrap amounts remain visible on public explorers. Confidentiality protects all internal waterfall terms, splits, balances, and payout sizes.
2. **Per-deposit upper bound:** `_mulBps` uses `euint64` arithmetic to stay well below Zama's 5M HCU depth limit, supporting single deposits up to `type(uint64).max / 10_000 = 1.844e15` micro-cUSDC (~$1.84B per period).
3. **Collaborator cap:** `MAX_COLLABORATORS = 8` ensures deterministic gas and HCU bounds inside `allocateCollaborators`.
4. **Live coverage:** The live BSC Testnet seeding covers one period (Tier 1) end to end. Multi-period straddling is demonstrated in the web simulator.

---

## Run Tests Locally

```bash
forge test -vv
```
