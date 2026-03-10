// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

import "forge-std/console.sol";

// External Libraries
import {Clones} from "@oz/proxy/Clones.sol";

import {IERC165} from "@oz/utils/introspection/IERC165.sol";

// Internal Dependencies
import {
    ModuleTest,
    CP_IModule,
    CP_IWorkflowCoordinator
} from "@unitTest/core-protocol/CP_ModuleTest.sol";

// Errors
import {OZErrors} from "@testUtilities/OZErrors.sol";

// SuT
import {
    PR_BountyClient,
    PR_IBountyClient,
    B_IPaymentClient
} from "@pr/PR_BountyClient.sol";

import {
    PR_BountyClient_Exposed
} from "@mocks/payments-and-rewards/PR_BountyClient_Exposed.sol";

contract PR_BountyClientTest is ModuleTest {
    // SuT
    PR_BountyClient_Exposed bountyClient;

    uint private constant _SENTINEL = type(uint).max;

    PR_IBountyClient.Contributor ALICE =
        PR_IBountyClient.Contributor(address(0xA11CE), 50_000_000);
    PR_IBountyClient.Contributor BOB =
        PR_IBountyClient.Contributor(address(0x606), 50_000_000);
    PR_IBountyClient.Contributor BEEF =
        PR_IBountyClient.Contributor(address(0xBEEF), 0);
    PR_IBountyClient.Contributor[] DEFAULT_CONTRIBUTORS;
    PR_IBountyClient.Contributor[] INVALID_CONTRIBUTORS;

    event BountyAdded(
        uint indexed bountyId,
        uint minimumPayoutAmount,
        uint maximumPayoutAmount,
        bytes details
    );

    event BountyUpdated(uint indexed bountyId, bytes details);

    event BountyLocked(uint indexed bountyId);

    event ClaimAdded(
        uint indexed claimId,
        uint indexed bountyId,
        PR_IBountyClient.Contributor[] contributors,
        bytes details
    );

    event ClaimContributorsUpdated(
        uint indexed claimId, PR_IBountyClient.Contributor[] contributors
    );

    event ClaimDetailsUpdated(uint indexed claimId, bytes details);

    event ClaimVerified(uint indexed claimId);

    function setUp() public {
        // Add Module to Mock CP_WorkflowCoordinator
        address impl = address(new PR_BountyClient_Exposed());
        bountyClient = PR_BountyClient_Exposed(Clones.clone(impl));

        _setUpOrchestrator(bountyClient);

        _authorizer.setIsAuthorized(address(this), true);

        DEFAULT_CONTRIBUTORS.push(ALICE);
        DEFAULT_CONTRIBUTORS.push(BOB);

        INVALID_CONTRIBUTORS.push(BEEF);

        bountyClient.init(_orchestrator, _METADATA, bytes(""));
    }

    //--------------------------------------------------------------------------
    // Test: Initialization

    function testSupportsInterface() public {
        assertTrue(
            bountyClient.supportsInterface(type(PR_IBountyClient).interfaceId)
        );
    }

    // This function also tests all the getters
    function testInit() public override(ModuleTest) {
        assertEq(bountyClient.getFlagCount(), 0);
        assertEq(bountyClient.getFlags(), 0);
    }

    function testReinitFails() public override(ModuleTest) {
        vm.expectRevert(OZErrors.Initializable__InvalidInitialization);
        bountyClient.init(_orchestrator, _METADATA, bytes(""));
    }

    //--------------------------------------------------------------------------
    // Modifier

    function testOnlyClaimContributor(
        address[] memory addrs,
        uint[] memory amounts,
        address addr
    ) public {
        addrs = cutArray(50, addrs); // cut to reasonable size
        uint length = addrs.length;
        vm.assume(length <= amounts.length);

        // Restrict amounts to 20_000 to test properly(doesnt overflow)
        amounts = cutAmounts(20_000_000_000_000, amounts);
        // => maxAmount = 20_000_000_000_000 * 50 = 1_000_000_000_000_000
        uint maxAmount = 1_000_000_000_000_000;
        PR_IBountyClient.Contributor[] memory contribs =
            createValidContributors(addrs, amounts);

        bountyClient.addBounty(1, maxAmount, bytes(""));

        bountyClient.addClaim(1, contribs, bytes(""));

        if (!contains(contribs, addr)) {
            vm.expectRevert(
                PR_IBountyClient.Module__PR_BountyClient__OnlyClaimContributor
                    .selector
            );
        }
        vm.prank(addr);
        bountyClient.updateClaimDetails(2, bytes("1"));
    }

    function testValidPayoutAmounts() public {
        //Check that internal function is in position
        vm.expectRevert(
            PR_IBountyClient.Module__PR_BountyClient__InvalidPayoutAmounts
            .selector
        );

        bountyClient.addBounty(1, 0, bytes(""));
    }

    function testValidArrayLengths(
        uint minimumPayoutAmountLength,
        uint maximumPayoutAmountLength,
        uint detailArrayLength
    ) public {
        if (
            minimumPayoutAmountLength == 0 || maximumPayoutAmountLength == 0
                || detailArrayLength == 0
                || maximumPayoutAmountLength != minimumPayoutAmountLength
                || detailArrayLength != minimumPayoutAmountLength
        ) {
            vm.expectRevert(
                PR_IBountyClient.Module__PR_BountyClient__InvalidArrayLengths
                    .selector
            );
        }

        bountyClient.validArrayLengthsCheck(
            minimumPayoutAmountLength,
            maximumPayoutAmountLength,
            detailArrayLength
        );
    }

    function testValidBountyId(uint usedIds, uint id) public {
        usedIds = bound(usedIds, 0, 1000);

        for (uint i; i < usedIds; i++) {
            bountyClient.addBounty(1, 1, bytes(""));
        }

        if (id > usedIds || id == 0) {
            vm.expectRevert(
                PR_IBountyClient.Module__PR_BountyClient__InvalidBountyId
                .selector
            );
        }

        bountyClient.getBountyInformation(id);
    }

    function testValidClaimId(uint usedIds, uint id) public {
        usedIds = bound(usedIds, 0, 1000);

        uint bountyId = bountyClient.addBounty(1, 100_000_000, bytes(""));

        for (uint i; i < usedIds; i++) {
            bountyClient.addClaim(bountyId, DEFAULT_CONTRIBUTORS, bytes(""));
        }

        if (id > usedIds + bountyId || id == 0 || id == bountyId) {
            vm.expectRevert(
                PR_IBountyClient.Module__PR_BountyClient__InvalidClaimId
                .selector
            );
        }

        bountyClient.getClaimInformation(id);
    }

    function test_validContributorsForBounty(
        uint minimumPayoutAmount,
        uint maximumPayoutAmount,
        address[] memory addrs,
        uint[] memory amounts
    ) public {
        uint length = addrs.length;
        vm.assume(length <= 50); // reasonable size
        vm.assume(length <= amounts.length);

        minimumPayoutAmount = bound(minimumPayoutAmount, 1, type(uint).max);
        maximumPayoutAmount = bound(maximumPayoutAmount, 1, type(uint).max);
        vm.assume(minimumPayoutAmount <= maximumPayoutAmount);

        // Restrict amounts to 20_000 to test properly(doesnt overflow)
        amounts = cutAmounts(20_000_000_000_000, amounts);

        // ID is 1
        bountyClient.addBounty(
            minimumPayoutAmount, maximumPayoutAmount, bytes("")
        );

        PR_IBountyClient.Contributor[] memory contribs =
            new PR_IBountyClient.Contributor[](length);

        if (length == 0) {
            vm.expectRevert(
                PR_IBountyClient.Module__PR_BountyClient__InvalidContributorsLength
                    .selector
            );

            bountyClient.addClaim(1, contribs, bytes(""));
        } else {
            for (uint i; i < length; i++) {
                contribs[i] = PR_IBountyClient.Contributor({
                    addr: addrs[i], claimAmount: amounts[i]
                });
            }

            uint totalAmount;
            PR_IBountyClient.Contributor memory currentContrib;
            // Check if it reached the end -> ClaimExceedsGivenPayoutAmounts will only be checked if it ran through everything
            bool reachedEnd;

            for (uint i; i < length; i++) {
                currentContrib = contribs[i];

                totalAmount += currentContrib.claimAmount;

                if (currentContrib.claimAmount == 0) {
                    vm.expectRevert(
                        PR_IBountyClient.Module__PR_BountyClient__InvalidContributorAmount
                            .selector
                    );
                    break;
                }

                if (
                    currentContrib.addr == address(0)
                        || currentContrib.addr == address(bountyClient)
                        || currentContrib.addr == address(_orchestrator)
                ) {
                    vm.expectRevert(
                        PR_IBountyClient.Module__PR_BountyClient__InvalidContributorAddress
                            .selector
                    );
                    break;
                }

                if (i == length - 1) {
                    reachedEnd = true;
                }
            }

            if (
                reachedEnd
                    && (totalAmount > maximumPayoutAmount
                        || totalAmount < minimumPayoutAmount)
            ) {
                vm.expectRevert(
                    PR_IBountyClient.Module__PR_BountyClient__ClaimExceedsGivenPayoutAmounts
                        .selector
                );
            }

            bountyClient.addClaim(1, contribs, bytes(""));
        }
    }

    function testNotClaimed(bool isClaimed) public {
        _token.mint(address(_fundingManager), 100_000_000);

        uint bountyId = bountyClient.addBounty(1, 100_000_000, bytes(""));
        uint claimId =
            bountyClient.addClaim(bountyId, DEFAULT_CONTRIBUTORS, bytes(""));

        if (isClaimed) {
            bountyClient.verifyClaim(claimId, DEFAULT_CONTRIBUTORS);
            vm.expectRevert(
                PR_IBountyClient.Module__PR_BountyClient__AlreadyClaimed
                .selector
            );
        }
        bountyClient.verifyClaim(claimId, DEFAULT_CONTRIBUTORS);
    }

    function testLocked(bool isLocked) public {
        _token.mint(address(_fundingManager), 100_000_000);

        uint bountyId = bountyClient.addBounty(1, 100_000_000, bytes(""));
        uint claimId =
            bountyClient.addClaim(bountyId, DEFAULT_CONTRIBUTORS, bytes(""));

        if (isLocked) {
            bountyClient.lockBounty(bountyId);
            vm.expectRevert(
                PR_IBountyClient.Module__PR_BountyClient__BountyLocked.selector
            );
        }
        bountyClient.verifyClaim(claimId, DEFAULT_CONTRIBUTORS);
    }

    function test_contributorsNotChanged_FailsGivenBountyIsChanged(
        address changeAddress,
        uint changeAmount
    ) public {
        changeAmount = bound(changeAmount, 1, 50_000_000);
        if (
            changeAddress == address(0)
                || changeAddress == address(bountyClient)
                || changeAddress == address(_orchestrator)
        ) {
            changeAddress = address(1);
        }
        _token.mint(address(_fundingManager), 100_000_000);

        uint bountyId = bountyClient.addBounty(1, 100_000_000, bytes(""));
        uint claimId =
            bountyClient.addClaim(bountyId, DEFAULT_CONTRIBUTORS, bytes(""));

        PR_IBountyClient.Contributor[] memory changedContributors =
        DEFAULT_CONTRIBUTORS;

        changedContributors[0] = PR_IBountyClient.Contributor({
            addr: changeAddress, claimAmount: changeAmount
        });
        bountyClient.updateClaimContributors(claimId, changedContributors);
        vm.expectRevert(
            PR_IBountyClient.Module__PR_BountyClient__ContributorsChanged
            .selector
        );

        bountyClient.verifyClaim(claimId, DEFAULT_CONTRIBUTORS);
    }

    function test_contributorsNotChanged_FailsGivenBountyArrayLengthHasChanged(
        address changeAddress,
        uint changeAmount
    ) public {
        changeAmount = bound(changeAmount, 1, 50_000_000);
        if (
            changeAddress == address(0)
                || changeAddress == address(bountyClient)
                || changeAddress == address(_orchestrator)
        ) {
            changeAddress = address(1);
        }
        _token.mint(address(_fundingManager), 150_000_000);

        uint bountyId = bountyClient.addBounty(1, 150_000_000, bytes(""));
        uint claimId =
            bountyClient.addClaim(bountyId, DEFAULT_CONTRIBUTORS, bytes(""));

        // Append element to contributor array to change the length
        DEFAULT_CONTRIBUTORS.push(
            PR_IBountyClient.Contributor({
                addr: changeAddress, claimAmount: changeAmount
            })
        );

        bountyClient.updateClaimContributors(claimId, DEFAULT_CONTRIBUTORS);

        // Remove appended element to check with original array
        DEFAULT_CONTRIBUTORS.pop();
        vm.expectRevert(
            PR_IBountyClient.Module__PR_BountyClient__ContributorsChanged
            .selector
        );
        bountyClient.verifyClaim(claimId, DEFAULT_CONTRIBUTORS);
    }

    //--------------------------------------------------------------------------
    // Getter
    // Just test if Modifier is in position, because otherwise trivial

    function testGetBountyInformationModifierInPosition() public {
        vm.expectRevert(
            PR_IBountyClient.Module__PR_BountyClient__InvalidBountyId.selector
        );
        bountyClient.getBountyInformation(0);
    }

    function testGetClaimInformationModifierInPosition() public {
        vm.expectRevert(
            PR_IBountyClient.Module__PR_BountyClient__InvalidClaimId.selector
        );
        bountyClient.getClaimInformation(0);
    }

    //--------------------------------------------------------------------------
    // Mutating Functions

    //-----------------------------------------
    // AddBounty

    function testAddBounty(
        uint minimumPayoutAmount,
        uint maximumPayoutAmount,
        bytes calldata details
    ) public {
        minimumPayoutAmount = bound(minimumPayoutAmount, 1, type(uint).max);
        maximumPayoutAmount = bound(maximumPayoutAmount, 1, type(uint).max);
        vm.assume(minimumPayoutAmount <= maximumPayoutAmount);

        //Check that internal function is in position

        vm.expectEmit(true, true, true, true);
        emit BountyAdded(1, minimumPayoutAmount, maximumPayoutAmount, details);

        bountyClient.addBounty(
            minimumPayoutAmount, maximumPayoutAmount, details
        );
    }

    function testAddBountyModifierInPosition() public {
        // validPayoutAmounts
        vm.expectRevert(
            PR_IBountyClient.Module__PR_BountyClient__InvalidPayoutAmounts
            .selector
        );
        bountyClient.addBounty(0, 0, bytes(""));

        // Set this address to not authorized to test the roles correctly
        _authorizer.setIsAuthorized(address(this), false);

        // onlyBountyAdmin
        vm.expectRevert(
            abi.encodeWithSelector(
                CP_IModule.Module__CallerNotAuthorized.selector,
                _authorizer.generateRoleId(
                    address(bountyClient), bountyClient.BOUNTY_ISSUER_ROLE()
                ),
                address(this)
            )
        );
        bountyClient.addBounty(0, 0, bytes(""));
    }

    //-----------------------------------------
    // AddBountyBatch

    function testAddBountyBatch(uint batchSize) public {
        // Reasonable batchSize
        batchSize = bound(batchSize, 1, 1000);

        uint minimumPayoutAmount = 1;
        uint maximumPayoutAmount = 2;
        bytes memory details = bytes("");

        uint[] memory minimumPayoutAmounts = new uint[](batchSize);
        uint[] memory maximumPayoutAmounts = new uint[](batchSize);
        bytes[] memory detailsBatch = new bytes[](batchSize);

        for (uint i; i < batchSize; i++) {
            minimumPayoutAmounts[i] = minimumPayoutAmount;
            maximumPayoutAmounts[i] = maximumPayoutAmount;
            detailsBatch[i] = details;
        }

        // Check that internal function is in position

        for (uint i = 0; i < batchSize; i++) {
            vm.expectEmit(true, true, true, true);
            emit BountyAdded(
                1 + i, minimumPayoutAmount, maximumPayoutAmount, details
            );
        }
        uint[] memory ids = bountyClient.addBountyBatch(
            minimumPayoutAmounts, maximumPayoutAmounts, detailsBatch
        );
        // Check if ids are correct
        assertEq(ids.length, batchSize);
        for (uint i; i < batchSize; i++) {
            assertEq(ids[i], i + 1);
        }
    }

    function testAddBountyBatchModifierInPosition() public {
        // Setup faulty arrays
        uint[] memory minimumPayoutAmounts = new uint[](1);
        minimumPayoutAmounts[0] = 2;
        uint[] memory maximumPayoutAmounts = new uint[](1);
        maximumPayoutAmounts[0] = 1;
        bytes[] memory details = new bytes[](1);
        details[0] = bytes("");

        // validArrayLengths
        vm.expectRevert(
            PR_IBountyClient.Module__PR_BountyClient__InvalidArrayLengths
            .selector
        );
        bountyClient.addBountyBatch(
            new uint[](0), maximumPayoutAmounts, details
        );

        // validPayoutAmounts
        vm.expectRevert(
            PR_IBountyClient.Module__PR_BountyClient__InvalidPayoutAmounts
            .selector
        );
        bountyClient.addBountyBatch(
            minimumPayoutAmounts, maximumPayoutAmounts, details
        );

        // Set this address to not authorized to test the roles correctly
        _authorizer.setIsAuthorized(address(this), false);

        // Set maximumPayoutAmounts[0] correctly
        maximumPayoutAmounts[0] = 2;

        // onlyBountyAdmin
        vm.expectRevert(
            abi.encodeWithSelector(
                CP_IModule.Module__CallerNotAuthorized.selector,
                _authorizer.generateRoleId(
                    address(bountyClient), bountyClient.BOUNTY_ISSUER_ROLE()
                ),
                address(this)
            )
        );
        bountyClient.addBountyBatch(
            minimumPayoutAmounts, maximumPayoutAmounts, details
        );
    }

    //-----------------------------------------
    // AddClaim

    function testAddClaim(
        uint times,
        address[] memory addrs,
        uint[] memory amounts,
        bytes calldata details
    ) public {
        addrs = cutArray(50, addrs); // cut to reasonable size
        uint length = addrs.length;
        vm.assume(length <= amounts.length);
        times = bound(times, 1, 50);

        // Restrict amounts to 20_000 to test properly(doesnt overflow)
        amounts = cutAmounts(20_000_000_000_000, amounts);
        // => maxAmount = 20_000_000_000_000 * 50 = 1_000_000_000_000_000
        uint maxAmount = 1_000_000_000_000_000;
        PR_IBountyClient.Contributor[] memory contribs =
            createValidContributors(addrs, amounts);

        bountyClient.addBounty(1, maxAmount, bytes(""));

        uint id;

        for (uint i = 0; i < times; i++) {
            vm.expectEmit(true, true, true, true);
            // id starts at 2 because the id counter starts at 1 and addBounty increases it by 1 again
            emit ClaimAdded(i + 2, 1, contribs, details);

            id = bountyClient.addClaim(1, contribs, details);
            assertEqualClaim(id, 1, contribs, details, false);

            // Assert set is filled correctly
            for (uint j; j < length; j++) {
                assertContributorAddressToClaimIdsContains(contribs[j].addr, id);
            }
        }
    }

    function testAddClaimModifierInPosition() public {
        bountyClient.addBounty(1, 1, bytes(""));

        // validBountyId
        vm.expectRevert(
            PR_IBountyClient.Module__PR_BountyClient__InvalidBountyId.selector
        );
        bountyClient.addClaim(0, DEFAULT_CONTRIBUTORS, bytes(""));

        // _validContributorsForBounty
        vm.expectRevert(
            PR_IBountyClient.Module__PR_BountyClient__InvalidContributorAmount
                .selector
        );
        bountyClient.addClaim(1, INVALID_CONTRIBUTORS, bytes(""));

        // notLocked
        bountyClient.lockBounty(1);

        vm.expectRevert(
            PR_IBountyClient.Module__PR_BountyClient__BountyLocked.selector
        );
        bountyClient.addClaim(1, DEFAULT_CONTRIBUTORS, bytes(""));

        // Set this address to not authorized to test the roles correctly
        _authorizer.setIsAuthorized(address(this), false);

        // onlyClaimAdmin
        vm.expectRevert(
            abi.encodeWithSelector(
                CP_IModule.Module__CallerNotAuthorized.selector,
                _authorizer.generateRoleId(
                    address(bountyClient), bountyClient.CLAIMANT_ROLE()
                ),
                address(this)
            )
        );
        bountyClient.addClaim(0, DEFAULT_CONTRIBUTORS, bytes(""));
    }

    //-----------------------------------------
    // UpdateBounty

    function testUpdateBounty(bytes calldata details) public {
        uint id = bountyClient.addBounty(1, 1, bytes(""));

        vm.expectEmit(true, true, true, true);
        emit BountyUpdated(1, details);

        bountyClient.updateBounty(id, details);

        assertEqualBounty(id, 1, 1, details, false);
    }

    function testUpdateBountyModifierInPosition() public {
        bountyClient.addBounty(1, 1, bytes(""));

        // validBountyId
        vm.expectRevert(
            PR_IBountyClient.Module__PR_BountyClient__InvalidBountyId.selector
        );
        bountyClient.updateBounty(0, bytes(""));

        // Set this address to not authorized to test the roles correctly
        _authorizer.setIsAuthorized(address(this), false);

        // onlyBountyAdmin
        vm.expectRevert(
            abi.encodeWithSelector(
                CP_IModule.Module__CallerNotAuthorized.selector,
                _authorizer.generateRoleId(
                    address(bountyClient), bountyClient.BOUNTY_ISSUER_ROLE()
                ),
                address(this)
            )
        );
        bountyClient.updateBounty(1, bytes(""));
        // Reset this address to authorized
        _authorizer.setIsAuthorized(address(this), true);

        // notLocked
        bountyClient.lockBounty(1);

        vm.expectRevert(
            PR_IBountyClient.Module__PR_BountyClient__BountyLocked.selector
        );
        bountyClient.updateBounty(1, bytes(""));
    }

    //-----------------------------------------
    // UpdateBounty

    function testLockBounty() public {
        uint id = bountyClient.addBounty(1, 1, bytes(""));

        vm.expectEmit(true, true, true, true);
        emit BountyLocked(1);

        bountyClient.lockBounty(1);

        assertEqualBounty(id, 1, 1, bytes(""), true);
    }

    function testLockBountyModifierInPosition() public {
        bountyClient.addBounty(1, 1, bytes(""));

        // validBountyId
        vm.expectRevert(
            PR_IBountyClient.Module__PR_BountyClient__InvalidBountyId.selector
        );
        bountyClient.lockBounty(0);

        // NotLocked
        bountyClient.lockBounty(1);
        vm.expectRevert(
            PR_IBountyClient.Module__PR_BountyClient__BountyLocked.selector
        );
        bountyClient.lockBounty(1);

        // Set this address to not authorized to test the roles correctly
        _authorizer.setIsAuthorized(address(this), false);

        // onlyBountyAdmin
        vm.expectRevert(
            abi.encodeWithSelector(
                CP_IModule.Module__CallerNotAuthorized.selector,
                _authorizer.generateRoleId(
                    address(bountyClient), bountyClient.BOUNTY_ISSUER_ROLE()
                ),
                address(this)
            )
        );
        bountyClient.lockBounty(0);
    }

    //-----------------------------------------
    // UpdateClaimContributors

    function testUpdateClaimContributors(
        address[] memory addrs,
        uint[] memory amounts
    ) public {
        addrs = cutArray(50, addrs); // cut to reasonable size
        uint length = addrs.length;
        vm.assume(length <= amounts.length);

        // Restrict amounts to 20_000 to test properly(doesnt overflow)
        amounts = cutAmounts(20_000_000_000_000, amounts);
        // => maxAmount = 20_000_000_000_000 * 50 = 1_000_000_000_000_000
        uint maxAmount = 1_000_000_000_000_000;

        PR_IBountyClient.Contributor[] memory contribs =
            createValidContributors(addrs, amounts);

        bountyClient.addBounty(1, maxAmount, bytes(""));
        uint id = bountyClient.addClaim(1, DEFAULT_CONTRIBUTORS, bytes(""));

        vm.expectEmit(true, true, true, true);
        emit ClaimContributorsUpdated(id, contribs);

        bountyClient.updateClaimContributors(id, contribs);

        assertEqualClaim(2, 1, contribs, bytes(""), false);

        // Check if default contributors are in the set
        // if not make sure their ClaimIds are removed
        if (!contains(contribs, DEFAULT_CONTRIBUTORS[0].addr)) {
            assertContributorAddressToClaimIdsContainsNot(
                DEFAULT_CONTRIBUTORS[0].addr, id
            );
        }
        if (!contains(contribs, DEFAULT_CONTRIBUTORS[1].addr)) {
            assertContributorAddressToClaimIdsContainsNot(
                DEFAULT_CONTRIBUTORS[1].addr, id
            );
        }

        // Assert set is filled correctly
        for (uint j; j < length; j++) {
            assertContributorAddressToClaimIdsContains(contribs[j].addr, id);
        }
    }

    function testUpdateClaimContributorsModifierInPosition() public {
        bountyClient.addBounty(1, 100_000_000, bytes(""));
        bountyClient.addClaim(1, DEFAULT_CONTRIBUTORS, bytes(""));

        bountyClient.addBounty(1, 100_000_000, bytes("")); // Id 3
        bountyClient.addClaim(3, DEFAULT_CONTRIBUTORS, bytes("")); // Id 4

        // validClaimId
        vm.expectRevert(
            PR_IBountyClient.Module__PR_BountyClient__InvalidClaimId.selector
        );
        bountyClient.updateClaimContributors(0, DEFAULT_CONTRIBUTORS);

        // _validContributorsForBounty
        vm.expectRevert(
            PR_IBountyClient.Module__PR_BountyClient__InvalidContributorAmount
                .selector
        );
        bountyClient.updateClaimContributors(2, INVALID_CONTRIBUTORS);

        // onlyClaimAdmin
        _authorizer.setIsAuthorized(address(this), false); // No access address
        vm.expectRevert(
            abi.encodeWithSelector(
                CP_IModule.Module__CallerNotAuthorized.selector,
                _authorizer.generateRoleId(
                    address(bountyClient), bountyClient.CLAIMANT_ROLE()
                ),
                address(this)
            )
        );
        bountyClient.updateClaimContributors(2, DEFAULT_CONTRIBUTORS);
        // Reset this address to authorized
        _authorizer.setIsAuthorized(address(this), true);

        // Reset this address to be authorized to test correctly
        _authorizer.setIsAuthorized(address(this), true);

        bountyClient.lockBounty(1);

        // notLocked
        vm.expectRevert(
            PR_IBountyClient.Module__PR_BountyClient__BountyLocked.selector
        );

        bountyClient.updateClaimContributors(2, DEFAULT_CONTRIBUTORS);

        // notClaimed
        _token.mint(address(_fundingManager), 100_000_000);
        bountyClient.verifyClaim(4, DEFAULT_CONTRIBUTORS);

        vm.expectRevert(
            PR_IBountyClient.Module__PR_BountyClient__AlreadyClaimed.selector
        );
        bountyClient.updateClaimContributors(4, DEFAULT_CONTRIBUTORS);
    }

    //-----------------------------------------
    // UpdateClaimDetails

    function testUpdateClaimDetails(bytes calldata details) public {
        bountyClient.addBounty(1, 100_000_000, bytes(""));
        bountyClient.addClaim(1, DEFAULT_CONTRIBUTORS, bytes(""));

        vm.expectEmit(true, true, true, true);
        emit ClaimDetailsUpdated(2, details);
        vm.prank(DEFAULT_CONTRIBUTORS[0].addr);
        bountyClient.updateClaimDetails(2, details);

        assertEqualClaim(2, 1, DEFAULT_CONTRIBUTORS, details, false);
    }

    function testUpdateClaimDetailsModifierInPosition() public {
        bountyClient.addBounty(1, 100_000_000, bytes(""));
        bountyClient.addClaim(1, DEFAULT_CONTRIBUTORS, bytes(""));

        bountyClient.addBounty(1, 100_000_000, bytes("")); // Id 3
        bountyClient.addClaim(3, DEFAULT_CONTRIBUTORS, bytes("")); // Id 4

        // validClaimId
        vm.expectRevert(
            PR_IBountyClient.Module__PR_BountyClient__InvalidClaimId.selector
        );
        bountyClient.updateClaimDetails(0, bytes(""));

        // onlyClaimContributor
        vm.expectRevert(
            PR_IBountyClient.Module__PR_BountyClient__OnlyClaimContributor
            .selector
        );
        bountyClient.updateClaimDetails(2, bytes(""));

        // notLocked
        bountyClient.lockBounty(1);

        vm.expectRevert(
            PR_IBountyClient.Module__PR_BountyClient__BountyLocked.selector
        );
        vm.prank(DEFAULT_CONTRIBUTORS[0].addr);
        bountyClient.updateClaimDetails(2, bytes(""));

        // notClaimed
        _token.mint(address(_fundingManager), 100_000_000);
        bountyClient.verifyClaim(4, DEFAULT_CONTRIBUTORS);

        vm.expectRevert(
            PR_IBountyClient.Module__PR_BountyClient__AlreadyClaimed.selector
        );
        vm.prank(DEFAULT_CONTRIBUTORS[0].addr);
        bountyClient.updateClaimDetails(4, bytes(""));
    }

    //-----------------------------------------
    // verifyClaim

    function testVerifyClaim(
        address[] memory addrs,
        uint[] memory amounts,
        bytes calldata details
    ) public {
        addrs = cutArray(50, addrs); // cut to reasonable size
        uint length = addrs.length;
        vm.assume(length <= amounts.length);

        // Restrict amounts to 20_000_000_000_000 to test properly(doesnt overflow)
        amounts = cutAmounts(20_000_000_000_000, amounts);
        // => maxAmount = 20_000_000_000_000 * 50 = 1_000_000_000_000_000
        uint maxAmount = 1_000_000_000_000_000;
        _token.mint(address(_fundingManager), maxAmount);

        PR_IBountyClient.Contributor[] memory contribs =
            createValidContributors(addrs, amounts);

        uint bountyId = bountyClient.addBounty(1, maxAmount, details);
        uint claimId = bountyClient.addClaim(bountyId, contribs, details);

        vm.expectEmit(true, true, true, true);
        emit ClaimVerified(claimId);

        bountyClient.verifyClaim(claimId, contribs);

        B_IPaymentClient.PaymentOrder[] memory orders =
            bountyClient.paymentOrders();

        assertEq(length, orders.length);

        // Amount of tokens that should be in the PR_RecurringPaymentsClient
        uint totalAmount;

        // Amount of tokens in a single order
        uint claimAmount;

        for (uint i = 0; i < length; i++) {
            claimAmount = contribs[i].claimAmount;
            totalAmount += claimAmount;

            assertEq(orders[i].recipient, contribs[i].addr);

            assertEq(orders[i].amount, claimAmount);

            // Decode start and end from flags and data
            bool hasStart = (uint(orders[i].flags) & (1 << 1)) != 0;
            bool hasEnd = (uint(orders[i].flags) & (1 << 3)) != 0;

            if (hasStart) {
                assertEq(uint(orders[i].data[0]), 0);
            }
            if (hasEnd) {
                assertEq(uint(orders[i].data[2]), 0);
            }
        }

        assertEqualClaim(claimId, bountyId, contribs, details, true);
    }

    function testVerifyClaimModifierInPosition() public {
        bountyClient.addBounty(1, 100_000_000, bytes(""));
        bountyClient.addClaim(1, DEFAULT_CONTRIBUTORS, bytes("")); // Id 2

        bountyClient.addBounty(1, 100_000_000, bytes("")); // Id 3
        bountyClient.addClaim(3, DEFAULT_CONTRIBUTORS, bytes("")); // Id 4

        // Set this address to not authorized to test the roles correctly
        _authorizer.setIsAuthorized(address(this), false);

        // onlyVerifyAdmin
        vm.expectRevert(
            abi.encodeWithSelector(
                CP_IModule.Module__CallerNotAuthorized.selector,
                _authorizer.generateRoleId(
                    address(bountyClient), bountyClient.VERIFIER_ROLE()
                ),
                address(this)
            )
        );
        bountyClient.verifyClaim(0, DEFAULT_CONTRIBUTORS);

        // Reset this address to authorized
        _authorizer.setIsAuthorized(address(this), true);

        // validClaimId
        vm.expectRevert(
            PR_IBountyClient.Module__PR_BountyClient__InvalidClaimId.selector
        );
        bountyClient.verifyClaim(0, DEFAULT_CONTRIBUTORS);

        // _contributorsNotChanged

        vm.expectRevert(
            PR_IBountyClient.Module__PR_BountyClient__ContributorsChanged
            .selector
        );
        bountyClient.verifyClaim(2, INVALID_CONTRIBUTORS);

        // notClaimed
        _token.mint(address(_fundingManager), 100_000_000);
        bountyClient.verifyClaim(2, DEFAULT_CONTRIBUTORS);

        vm.expectRevert(
            PR_IBountyClient.Module__PR_BountyClient__AlreadyClaimed.selector
        );
        bountyClient.verifyClaim(2, DEFAULT_CONTRIBUTORS);

        // notLocked
        bountyClient.lockBounty(3);

        vm.expectRevert(
            PR_IBountyClient.Module__PR_BountyClient__BountyLocked.selector
        );
        bountyClient.verifyClaim(4, DEFAULT_CONTRIBUTORS);
    }

    //--------------------------------------------------------------------------
    // Internal Functions

    function test_validPayoutAmounts(
        uint minimumPayoutAmount,
        uint maximumPayoutAmount
    ) public {
        if (
            minimumPayoutAmount == 0 || maximumPayoutAmount == 0
                || maximumPayoutAmount < minimumPayoutAmount
        ) {
            vm.expectRevert(
                PR_IBountyClient.Module__PR_BountyClient__InvalidPayoutAmounts
                    .selector
            );
        }

        bountyClient.direct__validPayoutAmounts(
            minimumPayoutAmount, maximumPayoutAmount
        );
    }

    function test_addBounty(
        uint testAmount,
        uint minimumPayoutAmount,
        uint maximumPayoutAmount,
        bytes calldata details
    ) public {
        testAmount = bound(testAmount, 1, 30); // Reasonable Amount
        minimumPayoutAmount = bound(minimumPayoutAmount, 1, type(uint).max);
        maximumPayoutAmount = bound(maximumPayoutAmount, 1, type(uint).max);
        vm.assume(minimumPayoutAmount <= maximumPayoutAmount);

        uint id;
        for (uint i; i < testAmount; i++) {
            vm.expectEmit(true, true, true, true);
            emit BountyAdded(
                i + 1, minimumPayoutAmount, maximumPayoutAmount, details
            );

            id = bountyClient.direct__addBounty(
                minimumPayoutAmount, maximumPayoutAmount, details
            );

            assertEqualBounty(
                id, minimumPayoutAmount, maximumPayoutAmount, details, false
            );
        }
    }

    //--------------------------------------------------------------------------
    // Helper

    function cutArray(uint size, address[] memory addrs)
        internal
        pure
        returns (address[] memory)
    {
        uint length = addrs.length;
        vm.assume(length > 0); // Array has to be at least 1

        if (length <= size) {
            return addrs;
        }

        address[] memory cutArry = new address[](size);
        for (uint i = 0; i < size - 1; i++) {
            cutArry[i] = addrs[i];
        }
        return cutArry;
    }

    function cutAmounts(uint maxAmount, uint[] memory amounts)
        internal
        pure
        returns (uint[] memory)
    {
        uint length = amounts.length;
        vm.assume(length > 0); // Array has to be at least 1

        for (uint i = 0; i < length; i++) {
            if (amounts[i] > maxAmount) {
                amounts[i] = maxAmount;
            }
        }
        return amounts;
    }

    function createPotentiallyInvalidContributors(
        address[] memory addrs,
        uint[] memory amounts
    ) internal view returns (PR_IBountyClient.Contributor[] memory) {
        uint length = addrs.length;
        assert(length <= amounts.length);
        address a;

        for (uint i; i < length; i++) {
            // Convert address(0) to address (1)
            a = addrs[i];
            if (
                a == address(0) || a == address(bountyClient)
                    || a == address(_orchestrator)
            ) addrs[i] = address(0x1);

            // Convert amount 0 to 1
            if (amounts[i] == 0) {
                amounts[i] = 1;
            }
            // If Higher than 1_000_000_000_000_000 convert to 1_000_000_000_000_000
            if (amounts[i] > 1_000_000_000_000_000) {
                amounts[i] = 1_000_000_000_000_000;
            }
        }

        PR_IBountyClient.Contributor[] memory contribs =
            new PR_IBountyClient.Contributor[](length);
        for (uint i; i < length; i++) {
            contribs[i] = PR_IBountyClient.Contributor({
                addr: addrs[i], claimAmount: amounts[i]
            });
        }
        return contribs;
    }

    function createValidContributors(
        address[] memory addrs,
        uint[] memory amounts
    ) internal view returns (PR_IBountyClient.Contributor[] memory) {
        uint length = addrs.length;
        assert(length <= amounts.length);
        address a;

        for (uint i; i < length; i++) {
            // Convert address(0) to address (1)
            a = addrs[i];
            if (
                a == address(0) || a == address(bountyClient)
                    || a == address(_orchestrator)
            ) addrs[i] = address(0x1);

            // Convert amount 0 to 1
            if (amounts[i] == 0) {
                amounts[i] = 1;
            }
        }

        PR_IBountyClient.Contributor[] memory contribs =
            new PR_IBountyClient.Contributor[](length);
        for (uint i; i < length; i++) {
            contribs[i] = PR_IBountyClient.Contributor({
                addr: addrs[i], claimAmount: amounts[i]
            });
        }
        return contribs;
    }

    function assertEqualBounty(
        uint idToProve,
        uint minimumPayoutAmountToTest,
        uint maximumPayoutAmountToTest,
        bytes memory detailsToTest,
        bool lockedToTest
    ) internal {
        PR_IBountyClient.Bounty memory
            currentBounty = bountyClient.getBountyInformation(idToProve);

        assertEq(currentBounty.minimumPayoutAmount, minimumPayoutAmountToTest);
        assertEq(currentBounty.maximumPayoutAmount, maximumPayoutAmountToTest);
        assertEq(currentBounty.details, detailsToTest);
        assertEq(currentBounty.locked, lockedToTest);
    }

    function assertEqualClaim(
        uint idToProve,
        uint bountyidToTest,
        PR_IBountyClient.Contributor[] memory contribsToTest,
        bytes memory detailsToTest,
        bool claimedToTest
    ) internal {
        PR_IBountyClient.Claim memory currentClaim =
            bountyClient.getClaimInformation(idToProve);

        PR_IBountyClient.Contributor[] memory currentContribs =
        currentClaim.contributors;

        uint length = currentContribs.length;

        assertEq(currentClaim.bountyId, bountyidToTest);
        assertEq(length, contribsToTest.length);
        for (uint i = 0; i < length; ++i) {
            assertEq(currentContribs[i].addr, contribsToTest[i].addr);
            assertEq(
                currentContribs[i].claimAmount, contribsToTest[i].claimAmount
            );
        }
        assertEq(currentClaim.details, detailsToTest);
        assertEq(currentClaim.claimed, claimedToTest);
    }

    function assertContributorAddressToClaimIdsContains(
        address contribAddress,
        uint claimId
    ) internal {
        uint[] memory claimIds = bountyClient.listClaimIdsForContributorAddress(
            contribAddress
        );
        uint length = claimIds.length;
        bool found;
        for (uint i = 0; i < length; i++) {
            if (claimIds[i] == claimId) {
                found = true;
                break;
            }
        }
        assertTrue(found);
    }

    function assertContributorAddressToClaimIdsContainsNot(
        address contribAddress,
        uint claimId
    ) internal {
        uint[] memory claimIds =
            bountyClient.listClaimIdsForContributorAddress(contribAddress);
        uint length = claimIds.length;
        bool found;
        for (uint i = 0; i < length; i++) {
            if (claimIds[i] == claimId) {
                found = true;
                break;
            }
        }
        assertFalse(found);
    }

    function contains(
        PR_BountyClient.Contributor[] memory searchThrough,
        address addr
    ) internal pure returns (bool) {
        uint lengthSearchFor = searchThrough.length;
        for (uint i = 0; i < lengthSearchFor; i++) {
            if (searchThrough[i].addr == addr) {
                return true;
            }
        }
        return false;
    }
}
