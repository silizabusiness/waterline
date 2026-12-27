// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {console2} from "forge-std/console2.sol";
import {TestFhevm, EncryptedInput, TypedValue} from "@fhevm/forge/TestFhevm.sol";
import {FhevmHCUMeter} from "@fhevm/forge/IFhevm.sol";
import {ebool, euint16, euint64, externalEuint16, externalEuint64} from "encrypted-types/EncryptedTypes.sol";
import {WaterlineDeal} from "../src/WaterlineDeal.sol";
import {MockConfidentialUSDC} from "./mocks/MockConfidentialUSDC.sol";

contract WaterlineDealTest is TestFhevm {
    WaterlineDeal public waterline;
    MockConfidentialUSDC public cusdc;

    Account creator;
    Account funder;
    Account collabA;
    Account collabB;
    Account collabC;
    Account globalAuditor;
    Account scopedAuditor;
    Account payer;
    Account observer;

    uint64 constant ONE_USDC = 1_000_000; // 6 decimals

    function setUp() public override {
        super.setUp();
        cusdc = new MockConfidentialUSDC();
        waterline = new WaterlineDeal(address(cusdc));

        creator = makeAccount("creator");
        funder = makeAccount("funder");
        collabA = makeAccount("collabA");
        collabB = makeAccount("collabB");
        collabC = makeAccount("collabC");
        globalAuditor = makeAccount("globalAuditor");
        scopedAuditor = makeAccount("scopedAuditor");
        payer = makeAccount("payer");
        observer = makeAccount("observer");

        cusdc.mint(payer.addr, 50_000 * ONE_USDC);
        vm.prank(payer.addr);
        cusdc.setOperator(address(waterline), uint48(block.timestamp + 30 days));
    }

    function _createStandardDeal() internal returns (uint256 dealId) {
        return _createDealWithShares(10_000 * ONE_USDC, 7000, 3000, 5000, 3000, 2000, globalAuditor.addr);
    }

    function _createDealWithShares(
        uint64 threshold,
        uint16 tier1Bps,
        uint16 tier2Bps,
        uint16 shareA,
        uint16 shareB,
        uint16 shareC,
        address auditorAddr
    ) internal returns (uint256 dealId) {
        TypedValue[] memory vals = new TypedValue[](6);
        vals[0] = tvUint64(threshold);
        vals[1] = tvUint16(tier1Bps);
        vals[2] = tvUint16(tier2Bps);
        vals[3] = tvUint16(shareA);
        vals[4] = tvUint16(shareB);
        vals[5] = tvUint16(shareC);

        EncryptedInput memory enc = encryptValues(vals, address(waterline), creator.addr);

        address[] memory collabs = new address[](3);
        collabs[0] = collabA.addr;
        collabs[1] = collabB.addr;
        collabs[2] = collabC.addr;

        externalEuint16[] memory encShares = new externalEuint16[](3);
        encShares[0] = enc.externalEuint16At(3);
        encShares[1] = enc.externalEuint16At(4);
        encShares[2] = enc.externalEuint16At(5);

        resetHCU();
        vm.prank(creator.addr);
        dealId = waterline.createDeal(
            WaterlineDeal.CreateDealParams({
                title: "Studio Nova - Game Revenue Waterfall",
                funder: funder.addr,
                auditor: auditorAddr,
                collaborators: collabs,
                encRecoupmentThreshold: enc.externalEuint64At(0),
                encTier1FunderBps: enc.externalEuint16At(1),
                encTier2FunderBps: enc.externalEuint16At(2),
                encCollaboratorSharesBps: encShares,
                inputProof: enc._ip
            })
        );
    }

    function _depositAndDistribute(uint256 dealId, Account memory from, uint64 clearAmount)
        internal
        returns (uint256 periodId)
    {
        (externalEuint64 encAmt, bytes memory proof) = encryptUint64(clearAmount, address(waterline), from.addr);
        resetHCU();
        vm.prank(from.addr);
        periodId = waterline.depositRevenue(dealId, encAmt, proof);

        resetHCU();
        waterline.computeWaterfallTier(dealId, periodId);

        resetHCU();
        waterline.allocateCollaborators(dealId, periodId);
    }

    // -------------------------------------------------------------------------
    // Core Waterfall & ACL Tests
    // -------------------------------------------------------------------------

    function test_createDeal_termsValidPubliclyDecryptable() public {
        uint256 dealId = _createStandardDeal();
        (,,,,, ebool termsValid) = waterline.getDealHandles(dealId);
        assertTrue(decryptPublic(termsValid), "standard deal terms should be valid");

        (euint64 thresh, euint16 t1, euint16 t2,,,) = waterline.getDealHandles(dealId);
        assertEq(decrypt(thresh, address(waterline), funder.key), 10_000 * ONE_USDC);
        assertEq(decrypt(t1, address(waterline), funder.key), 7000);
        assertEq(decrypt(t2, address(waterline), funder.key), 3000);

        assertEq(decrypt(waterline.getCollaboratorShareBps(dealId, collabA.addr), address(waterline), collabA.key), 5000);
        assertEq(decrypt(waterline.getCollaboratorShareBps(dealId, collabB.addr), address(waterline), collabB.key), 3000);
        assertEq(decrypt(waterline.getCollaboratorShareBps(dealId, collabC.addr), address(waterline), collabC.key), 2000);
    }

    function test_createDeal_invalidShareSumFlagged() public {
        uint256 dealId = _createDealWithShares(10_000 * ONE_USDC, 7000, 3000, 5000, 3000, 1000, address(0));
        (,,,,, ebool termsValid) = waterline.getDealHandles(dealId);
        assertFalse(decryptPublic(termsValid), "invalid share sum should be flagged false");
    }

    function test_tier1SingleDeposit() public {
        uint256 dealId = _createStandardDeal();
        uint256 p1 = _depositAndDistribute(dealId, payer, 6_000 * ONE_USDC);

        (euint64 dep, euint64 x1, euint64 x2, ebool reconciled) = waterline.getPeriodHandles(dealId, p1);
        assertTrue(decryptPublic(reconciled));
        assertEq(decrypt(dep, address(waterline), globalAuditor.key), 6_000 * ONE_USDC);
        assertEq(decrypt(x1, address(waterline), funder.key), 6_000 * ONE_USDC);
        assertEq(decrypt(x2, address(waterline), funder.key), 0);

        assertEq(decrypt(waterline.getPeriodAllocation(dealId, p1, funder.addr), address(waterline), funder.key), 4_200 * ONE_USDC);
        assertEq(decrypt(waterline.getPeriodAllocation(dealId, p1, collabA.addr), address(waterline), collabA.key), 900 * ONE_USDC);
        assertEq(decrypt(waterline.getPeriodAllocation(dealId, p1, collabB.addr), address(waterline), collabB.key), 540 * ONE_USDC);
        assertEq(decrypt(waterline.getPeriodAllocation(dealId, p1, collabC.addr), address(waterline), collabC.key), 360 * ONE_USDC);

        (,,, euint64 cumRev, ebool isRecouped,) = waterline.getDealHandles(dealId);
        assertEq(decrypt(cumRev, address(waterline), globalAuditor.key), 6_000 * ONE_USDC);
        assertFalse(decrypt(isRecouped, address(waterline), globalAuditor.key));
    }

    function test_straddlingDeposit_and_tier2PostRecoupment() public {
        uint256 dealId = _createStandardDeal();

        // Period 1: 6,000 cUSDC (Tier 1 only)
        _depositAndDistribute(dealId, payer, 6_000 * ONE_USDC);

        // Period 2: 8,000 cUSDC (straddles 10,000 threshold: x1=4,000 Tier 1, x2=4,000 Tier 2)
        uint256 p2 = _depositAndDistribute(dealId, payer, 8_000 * ONE_USDC);
        (, euint64 x1, euint64 x2, ebool rec2) = waterline.getPeriodHandles(dealId, p2);
        assertTrue(decryptPublic(rec2));
        assertEq(decrypt(x1, address(waterline), funder.key), 4_000 * ONE_USDC);
        assertEq(decrypt(x2, address(waterline), funder.key), 4_000 * ONE_USDC);
        assertEq(decrypt(waterline.getPeriodAllocation(dealId, p2, funder.addr), address(waterline), funder.key), 4_000 * ONE_USDC);
        assertEq(decrypt(waterline.getPeriodAllocation(dealId, p2, collabA.addr), address(waterline), collabA.key), 2_000 * ONE_USDC);
        assertEq(decrypt(waterline.getPeriodAllocation(dealId, p2, collabB.addr), address(waterline), collabB.key), 1_200 * ONE_USDC);
        assertEq(decrypt(waterline.getPeriodAllocation(dealId, p2, collabC.addr), address(waterline), collabC.key), 800 * ONE_USDC);

        // Period 3: 5,000 cUSDC (fully post-recoupment Tier 2)
        uint256 p3 = _depositAndDistribute(dealId, payer, 5_000 * ONE_USDC);
        (, euint64 x1_3, euint64 x2_3, ebool rec3) = waterline.getPeriodHandles(dealId, p3);
        assertTrue(decryptPublic(rec3));
        assertEq(decrypt(x1_3, address(waterline), funder.key), 0);
        assertEq(decrypt(x2_3, address(waterline), funder.key), 5_000 * ONE_USDC);
        assertEq(decrypt(waterline.getPeriodAllocation(dealId, p3, funder.addr), address(waterline), funder.key), 1_500 * ONE_USDC);
        assertEq(decrypt(waterline.getPeriodAllocation(dealId, p3, collabA.addr), address(waterline), collabA.key), 1_750 * ONE_USDC);
        assertEq(decrypt(waterline.getPeriodAllocation(dealId, p3, collabB.addr), address(waterline), collabB.key), 1_050 * ONE_USDC);
        assertEq(decrypt(waterline.getPeriodAllocation(dealId, p3, collabC.addr), address(waterline), collabC.key), 700 * ONE_USDC);

        // Total cumulative claimables = 19,000 cUSDC exact
        assertEq(decrypt(waterline.getClaimable(dealId, funder.addr), address(waterline), funder.key), 9_700 * ONE_USDC);
        assertEq(decrypt(waterline.getClaimable(dealId, collabA.addr), address(waterline), collabA.key), 4_650 * ONE_USDC);
        assertEq(decrypt(waterline.getClaimable(dealId, collabB.addr), address(waterline), collabB.key), 2_790 * ONE_USDC);
        assertEq(decrypt(waterline.getClaimable(dealId, collabC.addr), address(waterline), collabC.key), 1_860 * ONE_USDC);
    }

    function test_roundingRemainderInvariance_zeroDustLoss() public {
        uint256 dealId = _createDealWithShares(500_001, 6667, 3333, 3333, 3333, 3334, address(0));
        uint256 p1 = _depositAndDistribute(dealId, payer, 1_000_003);

        (,,, ebool reconciled) = waterline.getPeriodHandles(dealId, p1);
        assertTrue(decryptPublic(reconciled));

        uint64 f = decrypt(waterline.getPeriodAllocation(dealId, p1, funder.addr), address(waterline), funder.key);
        uint64 a = decrypt(waterline.getPeriodAllocation(dealId, p1, collabA.addr), address(waterline), collabA.key);
        uint64 b = decrypt(waterline.getPeriodAllocation(dealId, p1, collabB.addr), address(waterline), collabB.key);
        uint64 c = decrypt(waterline.getPeriodAllocation(dealId, p1, collabC.addr), address(waterline), collabC.key);
        assertEq(uint256(f) + uint256(a) + uint256(b) + uint256(c), 1_000_003);
    }

    function test_silentZeroTransferDefense_underfundedPayer() public {
        uint256 dealId = _createStandardDeal();
        cusdc.mint(observer.addr, 100 * ONE_USDC);
        vm.prank(observer.addr);
        cusdc.setOperator(address(waterline), uint48(block.timestamp + 1 days));

        uint256 p1 = _depositAndDistribute(dealId, observer, 5_000 * ONE_USDC);
        (euint64 dep,,, ebool reconciled) = waterline.getPeriodHandles(dealId, p1);
        assertTrue(decryptPublic(reconciled));
        assertEq(decrypt(dep, address(waterline), globalAuditor.key), 0);
        assertEq(decrypt(waterline.getClaimable(dealId, funder.addr), address(waterline), funder.key), 0);
    }

    function test_claim_transfersAndZerosBalance() public {
        uint256 dealId = _createStandardDeal();
        _depositAndDistribute(dealId, payer, 6_000 * ONE_USDC);

        resetHCU();
        vm.prank(collabA.addr);
        waterline.claim(dealId);

        assertEq(decrypt(cusdc.confidentialBalanceOf(collabA.addr), address(cusdc), collabA.key), 900 * ONE_USDC);
        assertEq(decrypt(waterline.getClaimable(dealId, collabA.addr), address(waterline), collabA.key), 0);

        vm.prank(observer.addr);
        vm.expectRevert(WaterlineDeal.NotDealParticipant.selector);
        waterline.claim(dealId);
    }

    function test_strictACLIsolation() public {
        uint256 dealId = _createStandardDeal();
        uint256 p1 = _depositAndDistribute(dealId, payer, 6_000 * ONE_USDC);

        euint64 allocA = waterline.getPeriodAllocation(dealId, p1, collabA.addr);
        euint64 allocB = waterline.getPeriodAllocation(dealId, p1, collabB.addr);
        euint16 shareB = waterline.getCollaboratorShareBps(dealId, collabB.addr);
        (euint64 thresh,,,,,) = waterline.getDealHandles(dealId);

        vm.expectRevert();
        this.tryDecryptUint64(allocA, observer.key);

        vm.expectRevert();
        this.tryDecryptUint64(allocB, collabA.key);

        vm.expectRevert();
        this.tryDecryptUint16(shareB, collabA.key);

        vm.expectRevert();
        this.tryDecryptUint64(thresh, collabA.key);

        vm.expectRevert();
        this.tryDecryptUint64(allocA, globalAuditor.key);

        vm.expectRevert();
        this.tryDecryptUint64(thresh, globalAuditor.key);
    }

    function test_verifyReconciliationOnchain_and_tamperReverts() public {
        uint256 dealId = _createStandardDeal();
        uint256 p1 = _depositAndDistribute(dealId, payer, 6_000 * ONE_USDC);

        (,,, ebool recHandle) = waterline.getPeriodHandles(dealId, p1);
        (bool clear, bytes memory proof) = decryptPublicWithSignatures(recHandle);
        assertTrue(clear);

        vm.expectRevert();
        waterline.verifyReconciliation(dealId, p1, abi.encode(false), proof);

        bytes memory badProof = bytes.concat(proof);
        badProof[badProof.length - 1] = bytes1(uint8(badProof[badProof.length - 1]) ^ 0x01);
        vm.expectRevert();
        waterline.verifyReconciliation(dealId, p1, abi.encode(true), badProof);

        waterline.verifyReconciliation(dealId, p1, abi.encode(clear), proof);
        (,,,, bool verified, bool result) = waterline.getPeriodMeta(dealId, p1);
        assertTrue(verified);
        assertTrue(result);
    }

    // -------------------------------------------------------------------------
    // Upgrade 1: Zero-Figure Milestone Attestation Tests
    // -------------------------------------------------------------------------

    function test_zeroFigureMilestoneAttestation_and_tamperReverts() public {
        uint256 dealId = _createStandardDeal();
        _depositAndDistribute(dealId, payer, 6_000 * ONE_USDC);
        _depositAndDistribute(dealId, payer, 8_000 * ONE_USDC); // Now recouped (14k >= 10k)!

        // Unauthorized user cannot publish milestone
        vm.prank(observer.addr);
        vm.expectRevert(WaterlineDeal.NotDealAdmin.selector);
        waterline.publishRecoupmentStatus(dealId);

        // Funder publishes recoupment status (still reveals ZERO amounts)
        vm.prank(funder.addr);
        waterline.publishRecoupmentStatus(dealId);

        (,,,, ebool isRecouped,) = waterline.getDealHandles(dealId);
        (bool clearRecouped, bytes memory proof) = decryptPublicWithSignatures(isRecouped);
        assertTrue(clearRecouped, "investor should be 100% recouped");

        // Tamper test: fake cleartext (false) reverts!
        vm.expectRevert();
        waterline.verifyRecoupmentStatus(dealId, abi.encode(false), proof);

        // Tamper test: corrupted proof reverts!
        bytes memory badProof = bytes.concat(proof);
        badProof[0] = bytes1(uint8(badProof[0]) ^ 0x01);
        vm.expectRevert();
        waterline.verifyRecoupmentStatus(dealId, abi.encode(true), badProof);

        // Valid KMS proof permanently attests milestone onchain
        waterline.verifyRecoupmentStatus(dealId, abi.encode(clearRecouped), proof);
        (bool pub, bool attested, bool res) = waterline.getDealMilestone(dealId);
        assertTrue(pub);
        assertTrue(attested);
        assertTrue(res);

        // Observer STILL cannot decrypt threshold or cumulative revenue
        (euint64 thresh,,, euint64 cumRev,,) = waterline.getDealHandles(dealId);
        vm.expectRevert();
        this.tryDecryptUint64(thresh, observer.key);
        vm.expectRevert();
        this.tryDecryptUint64(cumRev, observer.key);
    }

    // -------------------------------------------------------------------------
    // Upgrade 2: Period-Scoped Selective Auditor Disclosure Tests
    // -------------------------------------------------------------------------

    function test_periodScopedAuditorDisclosure_surgicalACLBoundary() public {
        // Create deal with NO global auditor
        uint256 dealId = _createDealWithShares(10_000 * ONE_USDC, 7000, 3000, 5000, 3000, 2000, address(0));
        uint256 p1 = _depositAndDistribute(dealId, payer, 6_000 * ONE_USDC);
        uint256 p2 = _depositAndDistribute(dealId, payer, 8_000 * ONE_USDC);

        // Grant scopedAuditor access STRICTLY to Period 2 total
        vm.prank(funder.addr);
        waterline.grantPeriodAuditor(dealId, p2, scopedAuditor.addr);
        assertTrue(waterline.isPeriodAuditor(dealId, p2, scopedAuditor.addr));
        assertFalse(waterline.isPeriodAuditor(dealId, p1, scopedAuditor.addr));

        // Scoped auditor CAN decrypt Period 2 aggregate total
        (euint64 dep2,,,) = waterline.getPeriodHandles(dealId, p2);
        assertEq(decrypt(dep2, address(waterline), scopedAuditor.key), 8_000 * ONE_USDC);

        // Scoped auditor CANNOT decrypt Period 1 total
        (euint64 dep1,,,) = waterline.getPeriodHandles(dealId, p1);
        vm.expectRevert();
        this.tryDecryptUint64(dep1, scopedAuditor.key);

        // Scoped auditor CANNOT decrypt Period 2 collaborator A allocation or cumulative revenue
        euint64 allocA2 = waterline.getPeriodAllocation(dealId, p2, collabA.addr);
        vm.expectRevert();
        this.tryDecryptUint64(allocA2, scopedAuditor.key);

        (,,, euint64 cumRev,,) = waterline.getDealHandles(dealId);
        vm.expectRevert();
        this.tryDecryptUint64(cumRev, scopedAuditor.key);
    }

    // -------------------------------------------------------------------------
    // Edge Cases & HCU Profiling
    // -------------------------------------------------------------------------

    function test_edgeCases_exactThresholdAndGuards() public {
        uint256 dealId = _createStandardDeal();
        uint256 p1 = _depositAndDistribute(dealId, payer, 10_000 * ONE_USDC);
        (, euint64 x1, euint64 x2, ebool rec) = waterline.getPeriodHandles(dealId, p1);
        assertTrue(decryptPublic(rec));
        assertEq(decrypt(x1, address(waterline), funder.key), 10_000 * ONE_USDC);
        assertEq(decrypt(x2, address(waterline), funder.key), 0);

        vm.expectRevert(WaterlineDeal.TierAlreadyComputed.selector);
        waterline.computeWaterfallTier(dealId, p1);

        vm.expectRevert(WaterlineDeal.PeriodAlreadyDistributed.selector);
        waterline.allocateCollaborators(dealId, p1);

        vm.expectRevert(WaterlineDeal.DealNotFound.selector);
        waterline.getDealMeta(999);
    }

    function test_hcuProfile_allFunctionsComfortablyWithinLimits() public {
        uint256 dealId = _createStandardDeal();
        FhevmHCUMeter memory mCreate = lastHCU();

        (externalEuint64 encAmt, bytes memory proof) = encryptUint64(8_000 * ONE_USDC, address(waterline), payer.addr);
        resetHCU();
        vm.prank(payer.addr);
        uint256 p1 = waterline.depositRevenue(dealId, encAmt, proof);
        FhevmHCUMeter memory mDeposit = lastHCU();

        resetHCU();
        waterline.computeWaterfallTier(dealId, p1);
        FhevmHCUMeter memory mTier = lastHCU();

        resetHCU();
        waterline.allocateCollaborators(dealId, p1);
        FhevmHCUMeter memory mAlloc = lastHCU();

        resetHCU();
        vm.prank(collabA.addr);
        waterline.claim(dealId);
        FhevmHCUMeter memory mClaim = lastHCU();

        console2.log("HCU createDeal            tx:", mCreate.transaction, "depth:", mCreate.maxHandle);
        console2.log("HCU depositRevenue        tx:", mDeposit.transaction, "depth:", mDeposit.maxHandle);
        console2.log("HCU computeWaterfallTier  tx:", mTier.transaction, "depth:", mTier.maxHandle);
        console2.log("HCU allocateCollaborators tx:", mAlloc.transaction, "depth:", mAlloc.maxHandle);
        console2.log("HCU claim                 tx:", mClaim.transaction, "depth:", mClaim.maxHandle);

        // Every single transaction stays well below Zama's 20M tx / 5M depth limits
        assertLt(mCreate.transaction, 20_000_000);
        assertLt(mDeposit.transaction, 20_000_000);
        assertLt(mTier.transaction, 20_000_000);
        assertLt(mTier.maxHandle, 5_000_000);
        assertLt(mAlloc.transaction, 20_000_000);
        assertLt(mAlloc.maxHandle, 5_000_000);
        assertLt(mClaim.transaction, 20_000_000);
    }

    // External helpers so vm.expectRevert() catches internal decrypt revert
    function tryDecryptUint64(euint64 handle, uint256 pk) external returns (uint64) {
        return decrypt(handle, address(waterline), pk);
    }

    function tryDecryptUint16(euint16 handle, uint256 pk) external returns (uint16) {
        return decrypt(handle, address(waterline), pk);
    }
}
