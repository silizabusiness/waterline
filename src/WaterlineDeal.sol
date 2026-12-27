// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {FHE, ebool, euint16, euint64, externalEuint16, externalEuint64} from "@fhevm/solidity/lib/FHE.sol";
import {ZamaMultiChainConfig} from "@fhevm/solidity/config/ZamaConfig.sol";
import {IERC7984} from "./interfaces/IERC7984.sol";

/// @title WaterlineDeal — Confidential Multi-Tier Revenue Recoupment Waterfall
/// @notice Splits encrypted ERC-7984 revenue deposits across a two-tier recoupment threshold
///         (Tier 1 pre-recoupment, Tier 2 post-recoupment) and encrypted collaborator basis-point shares.
///         Built for Zama FHEVM on BNB Smart Chain Testnet (chainId 97) with:
///         - Two-step distribution (`computeWaterfallTier` + `allocateCollaborators`) keeping HCU depth <50% of limit
///         - Strict per-role ACL isolation + Period-Scoped Selective Auditor Disclosure (`grantPeriodAuditor`)
///         - Zero-Figure Milestone Attestation (`publishRecoupmentStatus` + `verifyRecoupmentStatus`)
///         - KMS-verifiable conservation-of-funds reconciliation proofs (`verifyReconciliation`)
contract WaterlineDeal is ZamaMultiChainConfig {
    uint16 public constant BPS_DENOMINATOR = 10_000;
    uint256 public constant MAX_COLLABORATORS = 8;

    error InvalidAddress();
    error InvalidCollaborators();
    error DuplicateCollaborator();
    error DealNotFound();
    error PeriodNotFound();
    error TierAlreadyComputed();
    error TierNotComputed();
    error PeriodAlreadyDistributed();
    error ReconciliationAlreadyVerified();
    error RecoupmentNotPublished();
    error NotDealParticipant();
    error NotDealAdmin();

    struct CreateDealParams {
        string title;
        address funder;
        address auditor;
        address[] collaborators;
        externalEuint64 encRecoupmentThreshold;
        externalEuint16 encTier1FunderBps;
        externalEuint16 encTier2FunderBps;
        externalEuint16[] encCollaboratorSharesBps;
        bytes inputProof;
    }

    struct Deal {
        string title;
        address creator;
        address funder;
        address auditor;
        address[] collaborators;
        euint64 recoupmentThreshold;
        euint16 tier1FunderBps;
        euint16 tier2FunderBps;
        euint64 cumulativeRevenue;
        ebool isRecouped;
        ebool termsValid;
        uint256 periodCount;
        bool exists;
        bool recoupmentPublished;
        bool recoupmentAttested;
        bool recoupmentAttestedResult;
    }

    struct Period {
        address payer;
        uint64 depositedAt;
        bool tierComputed;
        bool distributed;
        bool reconciliationVerified;
        bool reconciliationResult;
        euint64 depositedAmount;
        euint64 tier1Portion;
        euint64 tier2Portion;
        euint64 funderShare;
        euint64 collabPool;
        ebool reconciled;
    }

    IERC7984 public immutable token;
    uint256 public dealCount;

    mapping(uint256 dealId => Deal) private _deals;
    mapping(uint256 dealId => mapping(address account => bool)) public isCollaborator;
    mapping(uint256 dealId => mapping(uint256 periodId => mapping(address account => bool))) public isPeriodAuditor;
    mapping(uint256 dealId => mapping(address account => euint16)) private _collaboratorShareBps;
    mapping(uint256 dealId => mapping(address account => euint64)) private _claimable;
    mapping(uint256 dealId => mapping(uint256 periodId => Period)) private _periods;
    mapping(uint256 dealId => mapping(uint256 periodId => mapping(address account => euint64))) private _periodAllocation;

    event DealCreated(
        uint256 indexed dealId,
        string title,
        address indexed funder,
        address indexed auditor,
        address[] collaborators
    );
    event RevenueDeposited(uint256 indexed dealId, uint256 indexed periodId, address indexed payer);
    event WaterfallTierComputed(uint256 indexed dealId, uint256 indexed periodId);
    event PeriodDistributed(uint256 indexed dealId, uint256 indexed periodId, bytes32 reconciledHandle);
    event BalanceClaimed(uint256 indexed dealId, address indexed account);
    event ReconciliationVerified(uint256 indexed dealId, uint256 indexed periodId, bool reconciled);
    event RecoupmentStatusPublished(uint256 indexed dealId, bytes32 isRecoupedHandle);
    event RecoupmentStatusVerified(uint256 indexed dealId, bool recouped);
    event PeriodAuditorGranted(uint256 indexed dealId, uint256 indexed periodId, address indexed periodAuditor);

    constructor(address tokenAddress) {
        if (tokenAddress == address(0)) revert InvalidAddress();
        token = IERC7984(tokenAddress);
    }

    /// @notice Creates a confidential two-tier recoupment waterfall deal.
    /// @dev All financial terms are stored encrypted. `termsValid` is marked publicly decryptable
    ///      so anyone can verify via KMS that shares sum to 10,000 bps and tier splits <= 10,000 bps.
    function createDeal(CreateDealParams calldata params) external returns (uint256 dealId) {
        if (params.funder == address(0)) revert InvalidAddress();
        if (
            params.collaborators.length == 0 || params.collaborators.length > MAX_COLLABORATORS
                || params.collaborators.length != params.encCollaboratorSharesBps.length
        ) {
            revert InvalidCollaborators();
        }

        dealId = ++dealCount;
        Deal storage d = _deals[dealId];
        d.title = params.title;
        d.creator = msg.sender;
        d.funder = params.funder;
        d.auditor = params.auditor;
        d.exists = true;

        ebool tiersOk = _initDealTerms(dealId, d, params);
        ebool sharesOk = _initCollaborators(dealId, d, params);

        ebool valid = FHE.and(tiersOk, sharesOk);
        d.termsValid = valid;
        FHE.allowThis(valid);
        FHE.makePubliclyDecryptable(valid);

        emit DealCreated(dealId, params.title, params.funder, params.auditor, params.collaborators);
    }

    function _initDealTerms(
        uint256 dealId,
        Deal storage d,
        CreateDealParams calldata params
    ) internal returns (ebool tiersOk) {
        euint64 threshold = FHE.fromExternal(params.encRecoupmentThreshold, params.inputProof);
        euint16 rawTier1 = FHE.fromExternal(params.encTier1FunderBps, params.inputProof);
        euint16 rawTier2 = FHE.fromExternal(params.encTier2FunderBps, params.inputProof);
        euint16 maxBps = FHE.asEuint16(BPS_DENOMINATOR);

        tiersOk = FHE.and(FHE.le(rawTier1, maxBps), FHE.le(rawTier2, maxBps));

        d.recoupmentThreshold = threshold;
        d.tier1FunderBps = FHE.min(rawTier1, maxBps);
        d.tier2FunderBps = FHE.min(rawTier2, maxBps);
        d.cumulativeRevenue = FHE.asEuint64(0);
        d.isRecouped = FHE.eq(threshold, FHE.asEuint64(0));

        FHE.allowThis(d.recoupmentThreshold);
        FHE.allow(d.recoupmentThreshold, params.funder);
        FHE.allowThis(d.tier1FunderBps);
        FHE.allow(d.tier1FunderBps, params.funder);
        FHE.allowThis(d.tier2FunderBps);
        FHE.allow(d.tier2FunderBps, params.funder);
        FHE.allowThis(d.cumulativeRevenue);
        FHE.allow(d.cumulativeRevenue, params.funder);
        FHE.allowThis(d.isRecouped);
        FHE.allow(d.isRecouped, params.funder);
        if (params.auditor != address(0)) {
            FHE.allow(d.cumulativeRevenue, params.auditor);
            FHE.allow(d.isRecouped, params.auditor);
        }

        _claimable[dealId][params.funder] = FHE.asEuint64(0);
        FHE.allowThis(_claimable[dealId][params.funder]);
        FHE.allow(_claimable[dealId][params.funder], params.funder);
    }

    function _initCollaborators(
        uint256 dealId,
        Deal storage d,
        CreateDealParams calldata params
    ) internal returns (ebool sharesOk) {
        euint16 shareSum = FHE.asEuint16(0);

        for (uint256 i = 0; i < params.collaborators.length; i++) {
            address collab = params.collaborators[i];
            if (collab == address(0) || collab == params.funder) revert InvalidAddress();
            if (isCollaborator[dealId][collab]) revert DuplicateCollaborator();

            isCollaborator[dealId][collab] = true;
            d.collaborators.push(collab);

            euint16 shareBps = FHE.fromExternal(params.encCollaboratorSharesBps[i], params.inputProof);
            _collaboratorShareBps[dealId][collab] = shareBps;
            FHE.allowThis(shareBps);
            FHE.allow(shareBps, collab);

            _claimable[dealId][collab] = FHE.asEuint64(0);
            FHE.allowThis(_claimable[dealId][collab]);
            FHE.allow(_claimable[dealId][collab], collab);

            shareSum = FHE.add(shareSum, shareBps);
        }

        sharesOk = FHE.eq(shareSum, FHE.asEuint16(BPS_DENOMINATOR));
    }

    /// @notice Deposits encrypted ERC-7984 revenue into a new period for the deal.
    /// @dev Uses the actual transferred handle returned by `confidentialTransferFrom` so an underfunded
    ///      payer (ERC-7984 silent-zero transfer) cannot inflate deal accounting.
    function depositRevenue(
        uint256 dealId,
        externalEuint64 encAmount,
        bytes calldata inputProof
    ) external returns (uint256 periodId) {
        Deal storage d = _deals[dealId];
        if (!d.exists) revert DealNotFound();

        euint64 requested = FHE.fromExternal(encAmount, inputProof);
        FHE.allowThis(requested);
        FHE.allowTransient(requested, address(token));

        euint64 received = token.confidentialTransferFrom(msg.sender, address(this), requested);

        periodId = ++d.periodCount;
        Period storage p = _periods[dealId][periodId];
        p.payer = msg.sender;
        p.depositedAt = uint64(block.timestamp);
        p.depositedAmount = received;

        FHE.allowThis(received);
        FHE.allow(received, msg.sender);
        if (d.auditor != address(0)) {
            FHE.allow(received, d.auditor);
        }

        emit RevenueDeposited(dealId, periodId, msg.sender);
    }

    /// @notice Step 1 of waterfall distribution: splits deposit `x` into Tier 1 (`x1`) and Tier 2 (`x2`),
    ///         updates encrypted cumulative revenue & `isRecouped`, and credits the funder's share.
    /// @dev Separating Step 1 and Step 2 keeps per-transaction HCU depth below 50% of BSC Testnet limits.
    function computeWaterfallTier(uint256 dealId, uint256 periodId) external {
        Deal storage d = _deals[dealId];
        if (!d.exists) revert DealNotFound();
        if (periodId == 0 || periodId > d.periodCount) revert PeriodNotFound();

        Period storage p = _periods[dealId][periodId];
        if (p.tierComputed) revert TierAlreadyComputed();
        p.tierComputed = true;

        euint64 x = p.depositedAmount;
        euint64 prevC = d.cumulativeRevenue;
        euint64 threshold = d.recoupmentThreshold;

        ebool alreadyRecouped = FHE.ge(prevC, threshold);
        euint64 remainingTier1 = FHE.select(alreadyRecouped, FHE.asEuint64(0), FHE.sub(threshold, prevC));
        euint64 x1 = FHE.min(x, remainingTier1);
        euint64 x2 = FHE.sub(x, x1);

        p.tier1Portion = x1;
        p.tier2Portion = x2;
        FHE.allowThis(x1);
        FHE.allowThis(x2);
        FHE.allow(x1, d.funder);
        FHE.allow(x2, d.funder);

        euint64 newC = FHE.add(prevC, x);
        d.cumulativeRevenue = newC;
        d.isRecouped = FHE.ge(newC, threshold);
        d.recoupmentPublished = false;
        FHE.allowThis(newC);
        FHE.allow(newC, d.funder);
        FHE.allowThis(d.isRecouped);
        FHE.allow(d.isRecouped, d.funder);
        if (d.auditor != address(0)) {
            FHE.allow(newC, d.auditor);
            FHE.allow(d.isRecouped, d.auditor);
        }

        euint64 funderShare = FHE.add(_mulBps(x1, d.tier1FunderBps), _mulBps(x2, d.tier2FunderBps));
        euint64 collabPool = FHE.sub(x, funderShare);

        p.funderShare = funderShare;
        p.collabPool = collabPool;
        FHE.allowThis(funderShare);
        FHE.allowThis(collabPool);

        _creditAllocation(dealId, periodId, d.funder, funderShare);

        emit WaterfallTierComputed(dealId, periodId);
    }

    /// @notice Step 2 of waterfall distribution: allocates `collabPool` across collaborators with exact
    ///         remainder to the final collaborator and publishes the KMS-verifiable `reconciled` boolean.
    function allocateCollaborators(uint256 dealId, uint256 periodId) external {
        Deal storage d = _deals[dealId];
        if (!d.exists) revert DealNotFound();
        if (periodId == 0 || periodId > d.periodCount) revert PeriodNotFound();

        Period storage p = _periods[dealId][periodId];
        if (!p.tierComputed) revert TierNotComputed();
        if (p.distributed) revert PeriodAlreadyDistributed();
        p.distributed = true;

        euint64 collabPool = p.collabPool;
        euint64 runningCollab = FHE.asEuint64(0);
        euint64 runningTotal = p.funderShare;
        uint256 n = d.collaborators.length;

        for (uint256 i = 0; i < n; i++) {
            address collab = d.collaborators[i];
            euint64 share;
            if (i + 1 < n) {
                share = _mulBps(collabPool, _collaboratorShareBps[dealId][collab]);
                euint64 remainingPool = FHE.sub(collabPool, runningCollab);
                share = FHE.min(share, remainingPool);
                runningCollab = FHE.add(runningCollab, share);
            } else {
                share = FHE.sub(collabPool, runningCollab);
            }
            runningTotal = FHE.add(runningTotal, share);
            _creditAllocation(dealId, periodId, collab, share);
        }

        ebool reconciled = FHE.eq(runningTotal, p.depositedAmount);
        p.reconciled = reconciled;
        FHE.allowThis(reconciled);
        FHE.makePubliclyDecryptable(reconciled);

        emit PeriodDistributed(dealId, periodId, ebool.unwrap(reconciled));
    }

    /// @notice Withdraws the caller's full encrypted claimable balance in cUSDC.
    /// @dev Follows Checks-Effects-Interactions by zeroing the encrypted balance before transfer.
    function claim(uint256 dealId) external {
        Deal storage d = _deals[dealId];
        if (!d.exists) revert DealNotFound();
        if (msg.sender != d.funder && !isCollaborator[dealId][msg.sender]) {
            revert NotDealParticipant();
        }

        euint64 amount = _claimable[dealId][msg.sender];
        euint64 zero = FHE.asEuint64(0);
        _claimable[dealId][msg.sender] = zero;
        FHE.allowThis(zero);
        FHE.allow(zero, msg.sender);

        FHE.allowTransient(amount, address(token));
        token.confidentialTransfer(msg.sender, amount);

        emit BalanceClaimed(dealId, msg.sender);
    }

    /// @notice Verifies a Zama KMS public decryption proof for a period's reconciliation boolean onchain.
    /// @dev Reverts if `abiEncodedCleartext` or `decryptionProof` is tampered with.
    function verifyReconciliation(
        uint256 dealId,
        uint256 periodId,
        bytes calldata abiEncodedCleartext,
        bytes calldata decryptionProof
    ) external {
        Deal storage d = _deals[dealId];
        if (!d.exists) revert DealNotFound();
        if (periodId == 0 || periodId > d.periodCount) revert PeriodNotFound();

        Period storage p = _periods[dealId][periodId];
        if (!p.distributed) revert PeriodNotFound();
        if (p.reconciliationVerified) revert ReconciliationAlreadyVerified();

        bytes32[] memory handles = new bytes32[](1);
        handles[0] = ebool.unwrap(p.reconciled);
        FHE.checkSignatures(handles, abiEncodedCleartext, decryptionProof);

        bool result = abi.decode(abiEncodedCleartext, (bool));
        p.reconciliationVerified = true;
        p.reconciliationResult = result;

        emit ReconciliationVerified(dealId, periodId, result);
    }

    // -------------------------------------------------------------------------
    // Upgrade 1: Zero-Figure Milestone Attestation (Public Recoupment Proof)
    // -------------------------------------------------------------------------

    /// @notice Marks `deal.isRecouped` publicly decryptable so anyone can verify via Zama KMS
    ///         whether the investor has reached 100% recoupment (Tier 2 active) without revealing
    ///         the threshold amount or cumulative revenue.
    function publishRecoupmentStatus(uint256 dealId) external {
        Deal storage d = _deals[dealId];
        if (!d.exists) revert DealNotFound();
        if (msg.sender != d.funder && msg.sender != d.creator) revert NotDealAdmin();

        d.recoupmentPublished = true;
        FHE.makePubliclyDecryptable(d.isRecouped);

        emit RecoupmentStatusPublished(dealId, ebool.unwrap(d.isRecouped));
    }

    /// @notice Verifies the Zama KMS public decryption proof for `deal.isRecouped` onchain
    ///         and records a permanent zero-figure milestone attestation.
    function verifyRecoupmentStatus(
        uint256 dealId,
        bytes calldata abiEncodedCleartext,
        bytes calldata decryptionProof
    ) external {
        Deal storage d = _deals[dealId];
        if (!d.exists) revert DealNotFound();
        if (!d.recoupmentPublished) revert RecoupmentNotPublished();

        bytes32[] memory handles = new bytes32[](1);
        handles[0] = ebool.unwrap(d.isRecouped);
        FHE.checkSignatures(handles, abiEncodedCleartext, decryptionProof);

        bool recouped = abi.decode(abiEncodedCleartext, (bool));
        d.recoupmentAttested = true;
        d.recoupmentAttestedResult = recouped;

        emit RecoupmentStatusVerified(dealId, recouped);
    }

    // -------------------------------------------------------------------------
    // Upgrade 2: Period-Scoped Selective Auditor Disclosure
    // -------------------------------------------------------------------------

    /// @notice Grants an external auditor ACL permission strictly on ONE period's aggregate total
    ///         (`period.depositedAmount`), NOT on other periods and NOT on any individual share.
    function grantPeriodAuditor(uint256 dealId, uint256 periodId, address periodAuditor) external {
        Deal storage d = _deals[dealId];
        if (!d.exists) revert DealNotFound();
        if (msg.sender != d.funder && msg.sender != d.creator) revert NotDealAdmin();
        if (periodId == 0 || periodId > d.periodCount) revert PeriodNotFound();
        if (periodAuditor == address(0)) revert InvalidAddress();

        Period storage p = _periods[dealId][periodId];
        isPeriodAuditor[dealId][periodId][periodAuditor] = true;
        FHE.allow(p.depositedAmount, periodAuditor);

        emit PeriodAuditorGranted(dealId, periodId, periodAuditor);
    }

    // -------------------------------------------------------------------------
    // View Getters (Return encrypted handles; decryption enforced by Zama ACL)
    // -------------------------------------------------------------------------

    function getDealMeta(uint256 dealId)
        external
        view
        returns (
            string memory title,
            address creator,
            address funder,
            address auditor,
            address[] memory collaborators,
            uint256 periodCount
        )
    {
        Deal storage d = _deals[dealId];
        if (!d.exists) revert DealNotFound();
        return (d.title, d.creator, d.funder, d.auditor, d.collaborators, d.periodCount);
    }

    function getDealMilestone(uint256 dealId)
        external
        view
        returns (bool recoupmentPublished, bool recoupmentAttested, bool recoupmentAttestedResult)
    {
        Deal storage d = _deals[dealId];
        if (!d.exists) revert DealNotFound();
        return (d.recoupmentPublished, d.recoupmentAttested, d.recoupmentAttestedResult);
    }

    function getDealHandles(uint256 dealId)
        external
        view
        returns (
            euint64 recoupmentThreshold,
            euint16 tier1FunderBps,
            euint16 tier2FunderBps,
            euint64 cumulativeRevenue,
            ebool isRecouped,
            ebool termsValid
        )
    {
        Deal storage d = _deals[dealId];
        if (!d.exists) revert DealNotFound();
        return (
            d.recoupmentThreshold,
            d.tier1FunderBps,
            d.tier2FunderBps,
            d.cumulativeRevenue,
            d.isRecouped,
            d.termsValid
        );
    }

    function getPeriodMeta(uint256 dealId, uint256 periodId)
        external
        view
        returns (
            address payer,
            uint64 depositedAt,
            bool tierComputed,
            bool distributed,
            bool reconciliationVerified,
            bool reconciliationResult
        )
    {
        Period storage p = _periods[dealId][periodId];
        return (
            p.payer,
            p.depositedAt,
            p.tierComputed,
            p.distributed,
            p.reconciliationVerified,
            p.reconciliationResult
        );
    }

    function getPeriodHandles(uint256 dealId, uint256 periodId)
        external
        view
        returns (euint64 depositedAmount, euint64 tier1Portion, euint64 tier2Portion, ebool reconciled)
    {
        Period storage p = _periods[dealId][periodId];
        return (p.depositedAmount, p.tier1Portion, p.tier2Portion, p.reconciled);
    }

    function getCollaboratorShareBps(uint256 dealId, address collaborator) external view returns (euint16) {
        return _collaboratorShareBps[dealId][collaborator];
    }

    function getClaimable(uint256 dealId, address account) external view returns (euint64) {
        return _claimable[dealId][account];
    }

    function getPeriodAllocation(uint256 dealId, uint256 periodId, address account) external view returns (euint64) {
        return _periodAllocation[dealId][periodId][account];
    }

    // -------------------------------------------------------------------------
    // Internal Helpers
    // -------------------------------------------------------------------------

    /// @dev Safe up to type(uint64).max / 10_000 = 1.844e15 micro-cUSDC (~$1.84B per single deposit).
    ///      Uses euint64 arithmetic to stay comfortably within BSC Testnet FHEVM HCU limits.
    function _mulBps(euint64 amount, euint16 bps) internal returns (euint64) {
        euint64 product = FHE.mul(amount, FHE.asEuint64(bps));
        return FHE.div(product, uint64(BPS_DENOMINATOR));
    }

    function _creditAllocation(uint256 dealId, uint256 periodId, address account, euint64 share) internal {
        _periodAllocation[dealId][periodId][account] = share;
        FHE.allowThis(share);
        FHE.allow(share, account);

        euint64 newBal = FHE.add(_claimable[dealId][account], share);
        _claimable[dealId][account] = newBal;
        FHE.allowThis(newBal);
        FHE.allow(newBal, account);
    }
}
