// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.0;

import {console2} from "forge-std/console2.sol";

// Internal Dependencies
import {
    E2ETest,
    CP_ICoordinatorFactory,
    CP_IWorkflowCoordinator
} from "test/e2e/E2ETest.sol";
import {L_DependencyReceiver} from "@lib/L_DependencyReceiver.sol";

// Bounty Factory Interfaces
import {WF_IBounty} from "@wf/interfaces/WF_IBounty.sol";
import {PR_IBountyClient} from "@pr/interfaces/PR_IBountyClient.sol";
import {AG_IAuthorizer} from "@ag/interfaces/AG_IAuthorizer.sol";
import {VM_IDepositVault} from "@vm/interfaces/VM_IDepositVault.sol";

// Contracts
import {WF_Bounty} from "@wf/WF_Bounty.sol";
import {PR_BountyClient} from "@pr/PR_BountyClient.sol";

// External
import {IERC20} from "@oz/token/ERC20/IERC20.sol";
import {IERC165} from "@oz/utils/introspection/IERC165.sol";

// Mocks
import {ERC20Mock} from "test/utils/mocks/ERC20Mock.sol";
import {HelperConfig} from "script/utils/HelperConfig.s.sol";

/**
 * @title Bounty Factory Workflow E2E Test
 *
 * @notice End-to-end test for creating and interacting with Bounty workflows.
 *         This test covers:
 *         1. Deploying the Bounty Factory
 *         2. Creating a Bounty workflow instance via the factory
 *         3. Adding bounties
 *         4. Adding claims with contributors
 *         5. Verifying claims
 *
 * @dev This test supports two modes:
 *      - Fork Mode: When RPC_URL env var is set, uses real mainnet tokens (USDC)
 *      - Mock Mode: Otherwise, uses mock ERC20 tokens
 *
 *      Run fork mode: RPC_URL=<your_rpc> forge test --match-contract WF_BountyE2E -vvv
 *      Run mock mode: forge test --match-contract WF_BountyE2E -vvv
 *
 * @author Mosaic
 */
contract WF_BountyE2E is E2ETest {
    // ==========================================================================
    // Mainnet Addresses (for fork mode)
    // ==========================================================================

    HelperConfig private helperConfig = new HelperConfig();
    address public USDC = helperConfig.getUsdc();
    address public USDC_WHALE = 0x55FE002aefF02F77364de339a1292923A15844B8;

    // ==========================================================================
    // Test State
    // ==========================================================================

    // Module Configurations for the E2E test
    CP_ICoordinatorFactory.ModuleConfig[] moduleConfigurations;

    // Test addresses
    address testUser1 = address(0xA11CE);
    address testUser2 = address(0xB06);

    // Token address (real USDC in fork mode, mock token otherwise)
    address paymentToken;

    // Mock token (only used in non-fork mode)
    ERC20Mock mockToken;

    // Factory orchestrator
    CP_IWorkflowCoordinator factoryOrchestrator;

    // Created Bounty workflow instance
    CP_IWorkflowCoordinator bountyOrchestrator;
    PR_IBountyClient bountyClient;

    // Mode flags
    bool isForkMode;

    // Token decimal scaling (6 for USDC, 18 for mock)
    uint tokenDecimals;

    function setUp() public override {
        // Run a fork test if RPC_URL is available
        isForkMode = _tryFork();

        if (isForkMode) {
            console2.log("Running in FORK mode with real USDC");
            console2.log("Forked at block:", block.number);
            console2.log(
                "Balance of whale:", IERC20(USDC).balanceOf(USDC_WHALE)
            );

            paymentToken = USDC;
            tokenDecimals = 6;

            // Setup E2E framework on fork
            super.setUp();

            // Fund test users from whale
            _fundTestUsersFromWhale();
        } else {
            console2.log("Running in MOCK mode with ERC20Mock");

            // Setup common E2E framework
            super.setUp();

            // Deploy mock payment token
            mockToken = new ERC20Mock("Payment Token", "PAY");
            paymentToken = address(mockToken);
            tokenDecimals = 18;
        }

        // Setup modules (same for both modes)
        _setupModules();

        // Create the factory orchestrator
        CP_ICoordinatorFactory.WorkflowConfig memory workflowConfig =
            CP_ICoordinatorFactory.WorkflowConfig({
                independentUpdates: false, independentUpdateAdmin: address(0)
            });

        factoryOrchestrator =
            _create_E2E_Orchestrator(workflowConfig, moduleConfigurations);

        console2.log("Factory Orchestrator:", address(factoryOrchestrator));
    }

    // ==========================================================================
    // Fork Setup Helpers
    // ==========================================================================

    function _tryFork() internal returns (bool success) {
        try vm.envString("RPC_URL") returns (string memory rpcUrl) {
            try vm.createSelectFork(rpcUrl) returns (uint) {
                return true;
            } catch {
                console2.log("Failed to create fork from RPC_URL");
                return false;
            }
        } catch {
            return false;
        }
    }

    function _fundTestUsersFromWhale() internal {
        vm.prank(USDC_WHALE);
        IERC20(USDC).transfer(testUser1, 100_000e6);
        console2.log(
            "Funded testUser1 with USDC:", IERC20(USDC).balanceOf(testUser1)
        );

        console2.log(
            "Current Balance of whale:", IERC20(USDC).balanceOf(USDC_WHALE)
        );
    }

    function _setupModules() internal {
        // FundingManager - Deposit Vault
        setUpDepositVaultFundingManager();
        moduleConfigurations.push(
            CP_ICoordinatorFactory.ModuleConfig(
                metadata_VM_DepositVault, abi.encode(paymentToken)
            )
        );

        // Authorizer - Roles
        setUpRoleAuthorizer();
        moduleConfigurations.push(
            CP_ICoordinatorFactory.ModuleConfig(
                metadata_AG_Roles, abi.encode(testUser1)
            )
        );

        // PaymentProcessor
        setUpSimplePaymentProcessor();
        moduleConfigurations.push(
            CP_ICoordinatorFactory.ModuleConfig(
                metadata_PR_SimplePaymentProcessor, abi.encode("")
            )
        );

        // Bounty Factory
        setUpBountyFactory();
        moduleConfigurations.push(
            CP_ICoordinatorFactory.ModuleConfig(
                metadata_WF_Bounty, abi.encode(address(orchestratorFactory))
            )
        );

        // Register Bounty Client for child orchestrators
        setUpBountyClient();
    }

    // ==========================================================================
    // Test Cases
    // ==========================================================================

    function test_e2e_BountyFactoryCreation() public view {
        // Verify factoryOrchestrator has the expected modules
        address[] memory modules = factoryOrchestrator.listModules();
        assertEq(
            modules.length,
            moduleConfigurations.length,
            "Modules length mismatch"
        );

        // Verify the Bounty Factory module is present
        address factoryModule = L_DependencyReceiver.findModuleByInterface(
            factoryOrchestrator, type(WF_IBounty).interfaceId
        );
        assertTrue(factoryModule != address(0), "Bounty Factory not found");
    }

    function test_e2e_CreateBountyInstance() public {
        _createBountyInstance();

        // Verify the Bounty workflow was created
        assertTrue(
            address(bountyOrchestrator) != address(0),
            "Bounty Orchestrator should be created"
        );
        assertTrue(
            address(bountyClient) != address(0),
            "Bounty Client module should be found"
        );

        if (isForkMode) {
            console2.log("Created Bounty workflow with real USDC");
        }
    }

    function test_e2e_AddBounty() public {
        _createBountyInstance();
        _fundOrchestrator();
        _grantRoles();

        uint bountyId = _addBounty();

        // Verify bounty was created
        PR_IBountyClient.Bounty memory bounty =
            bountyClient.getBountyInformation(bountyId);

        assertEq(
            bounty.minimumPayoutAmount, _amount(100), "Min payout mismatch"
        );
        assertEq(
            bounty.maximumPayoutAmount, _amount(500), "Max payout mismatch"
        );
        assertFalse(bounty.locked, "Bounty should not be locked");
    }

    function test_e2e_AddAndVerifyClaim() public {
        _createBountyInstance();
        _fundOrchestrator();
        _grantRoles();

        uint bountyId = _addBounty();
        uint claimId = _addClaim(bountyId);

        // Verify claim before verification
        PR_IBountyClient.Claim memory claim =
            bountyClient.getClaimInformation(claimId);

        assertEq(claim.bountyId, bountyId, "Claim bountyId mismatch");
        assertFalse(claim.claimed, "Claim should not be claimed yet");

        // Get initial balances
        uint user1BalanceBefore = IERC20(paymentToken).balanceOf(testUser1);
        uint user2BalanceBefore = IERC20(paymentToken).balanceOf(testUser2);

        // Verify the claim
        _verifyClaim(claimId);

        // Check claim is now verified
        claim = bountyClient.getClaimInformation(claimId);
        assertTrue(claim.claimed, "Claim should be marked as claimed");

        // Check contributors received payment
        assertEq(
            IERC20(paymentToken).balanceOf(testUser1) - user1BalanceBefore,
            _amount(180),
            "testUser1 should receive 180 tokens"
        );
        assertEq(
            IERC20(paymentToken).balanceOf(testUser2) - user2BalanceBefore,
            _amount(120),
            "testUser2 should receive 120 tokens"
        );
    }

    function test_e2e_FullWorkflow() public {
        // Create instance
        _createBountyInstance();

        // Fund orchestrator
        _fundOrchestrator();

        // Grant roles
        _grantRoles();

        // Add bounty
        uint bountyId = _addBounty();

        // Add claim
        uint claimId = _addClaim(bountyId);

        // Verify claim (triggers payment)
        _verifyClaim(claimId);

        console2.log("===========================================");
        if (isForkMode) {
            console2.log("Full Bounty Factory FORK Test Complete!");
            console2.log("Used real USDC from mainnet");
        } else {
            console2.log("Full Bounty Factory E2E Test Complete!");
            console2.log("Used mock ERC20 tokens");
        }
        console2.log("===========================================");
    }

    // ==========================================================================
    // Internal Helper Functions
    // ==========================================================================

    /// @dev Scales amount to correct decimals (6 for USDC, 18 for mock)
    function _amount(uint value) internal view returns (uint) {
        return value * (10 ** tokenDecimals);
    }

    function _createBountyInstance() internal {
        // Get reference to the Bounty Factory
        address factoryAddress = L_DependencyReceiver.findModuleByInterface(
            factoryOrchestrator, type(WF_IBounty).interfaceId
        );
        WF_Bounty factory = WF_Bounty(factoryAddress);

        // Create the Bounty workflow config
        WF_IBounty.BountyWorkflowConfig memory config =
            WF_IBounty.BountyWorkflowConfig({paymentToken: paymentToken});

        // Create the Bounty workflow
        vm.startPrank(testUser1);
        (address orchestratorAddr,) = factory.createBountyWorkflow(config);
        vm.stopPrank();

        bountyOrchestrator = CP_IWorkflowCoordinator(orchestratorAddr);

        // Find the Bounty Client module in the created orchestrator
        address bountyClientAddr = L_DependencyReceiver.findModuleByInterface(
            bountyOrchestrator, type(PR_IBountyClient).interfaceId
        );
        require(
            bountyClientAddr != address(0),
            "Bounty Client module not found in orchestrator"
        );
        bountyClient = PR_IBountyClient(bountyClientAddr);

        console2.log("Bounty Orchestrator:", orchestratorAddr);
        console2.log("Bounty Client Module:", bountyClientAddr);
    }

    function _fundOrchestrator() internal {
        uint depositAmount = isForkMode ? 10_000e6 : 1000e18;

        VM_IDepositVault fundingManager =
            VM_IDepositVault(address(bountyOrchestrator.fundingManager()));

        if (!isForkMode) {
            // Mint mock tokens
            mockToken.mint(testUser1, depositAmount);
        }

        vm.startPrank(testUser1);
        IERC20(paymentToken).approve(address(fundingManager), depositAmount);
        fundingManager.deposit(depositAmount);
        vm.stopPrank();

        console2.log("Deposited:", depositAmount, "tokens");
    }

    function _grantRoles() internal {
        PR_BountyClient bc = PR_BountyClient(address(bountyClient));
        vm.startPrank(testUser1);
        bc.grantModuleRole(bc.BOUNTY_ISSUER_ROLE(), testUser1);
        bc.grantModuleRole(bc.CLAIMANT_ROLE(), testUser1);
        bc.grantModuleRole(bc.VERIFIER_ROLE(), testUser1);
        vm.stopPrank();

        console2.log("Granted all roles to testUser1");
    }

    function _addBounty() internal returns (uint bountyId) {
        uint minimumPayoutAmount = _amount(100);
        uint maximumPayoutAmount = _amount(500);
        bytes memory details = "Complete the smart contract audit";

        vm.prank(testUser1);
        bountyId = bountyClient.addBounty(
            minimumPayoutAmount, maximumPayoutAmount, details
        );

        console2.log("Bounty Created! ID:", bountyId);
    }

    function _addClaim(uint bountyId) internal returns (uint claimId) {
        // Define contributors
        PR_IBountyClient.Contributor[] memory contributors =
            new PR_IBountyClient.Contributor[](2);

        contributors[0] = PR_IBountyClient.Contributor({
            addr: testUser1, claimAmount: _amount(180)
        });

        contributors[1] = PR_IBountyClient.Contributor({
            addr: testUser2, claimAmount: _amount(120)
        });

        bytes memory claimDetails = "Audit completed with findings";

        vm.prank(testUser1);
        claimId = bountyClient.addClaim(bountyId, contributors, claimDetails);

        console2.log("Claim Created! ID:", claimId);
    }

    function _verifyClaim(uint claimId) internal {
        // Get the claim to retrieve contributors
        PR_IBountyClient.Claim memory claim =
            bountyClient.getClaimInformation(claimId);

        // Verify the claim (triggers payout)
        vm.prank(testUser1);
        bountyClient.verifyClaim(claimId, claim.contributors);

        console2.log("Claim Verified! Payouts executed.");
    }
}
