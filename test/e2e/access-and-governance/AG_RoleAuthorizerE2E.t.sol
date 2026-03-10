// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.0;

import "forge-std/console.sol";

// SuT
import {AG_Roles} from "@ag/AG_Roles.sol";

// Internal Dependencies
import {
    E2ETest,
    CP_ICoordinatorFactory,
    CP_IWorkflowCoordinator
} from "test/e2e/E2ETest.sol";

// Modules that are used in this E2E test
import {VM_DepositVault} from "@vm/VM_DepositVault.sol";
import {
    PR_BountyClient,
    PR_IBountyClient,
    B_IPaymentClient
} from "@pr/PR_BountyClient.sol";

contract RoleAuthorizerE2E is E2ETest {
    // Module Configurations for the current E2E test. Should be filled during setUp() call.
    CP_ICoordinatorFactory.ModuleConfig[] moduleConfigurations;

    // E2E Test Variables
    address orchestratorAdmin = makeAddr("orchestratorAdmin");
    address bountyVerifier = makeAddr("bountyVerifier");
    address bountySubmitter = makeAddr("bountySubmitter");

    function setUp() public override {
        // Setup common E2E framework
        super.setUp();

        // Set Up individual Modules the E2E test is going to use and store their configurations:
        // NOTE: It's important to store the module configurations in order, since _create_E2E_Orchestrator() will copy from the array.
        // The order should be:
        //      moduleConfigurations[0]  => FundingManager
        //      moduleConfigurations[1]  => Authorizer
        //      moduleConfigurations[2]  => PaymentProcessor
        //      moduleConfigurations[3:] => Additional Logic Modules

        // FundingManager
        setUpDepositVaultFundingManager();
        moduleConfigurations.push(
            CP_ICoordinatorFactory.ModuleConfig(
                metadata_VM_DepositVault, abi.encode(address(token))
            )
        );

        // Authorizer
        setUpRoleAuthorizer();
        moduleConfigurations.push(
            CP_ICoordinatorFactory.ModuleConfig(
                metadata_AG_Roles, abi.encode(address(this))
            )
        );

        // PaymentProcessor
        setUpSimplePaymentProcessor();
        moduleConfigurations.push(
            CP_ICoordinatorFactory.ModuleConfig(
                metadata_PR_SimplePaymentProcessor, bytes("")
            )
        );

        // Additional Logic Modules
        setUpBountyClient();
        moduleConfigurations.push(
            CP_ICoordinatorFactory.ModuleConfig(
                metadata_PR_BountyClient, bytes("")
            )
        );
    }

    function test_e2e_RoleAuthorizer() public {
        //--------------------------------------------------------------------------
        // CP_WorkflowCoordinator Initialization
        //--------------------------------------------------------------------------
        CP_ICoordinatorFactory.WorkflowConfig memory workflowConfig =
            CP_ICoordinatorFactory.WorkflowConfig({
                independentUpdates: false, independentUpdateAdmin: address(0)
            });

        CP_IWorkflowCoordinator orchestrator =
            _create_E2E_Orchestrator(workflowConfig, moduleConfigurations);

        VM_DepositVault fundingManager =
            VM_DepositVault(address(orchestrator.fundingManager()));

        AG_Roles authorizer = AG_Roles(address(orchestrator.authorizer()));

        // Find PR_BountyClient
        PR_BountyClient bountyClient;

        address[] memory modulesList = orchestrator.listModules();
        for (uint i; i < modulesList.length; ++i) {
            try PR_IBountyClient(modulesList[i]).isExistingBountyId(0) returns (
                bool
            ) {
                bountyClient = PR_BountyClient(modulesList[i]);
                break;
            } catch {
                continue;
            }
        }

        //--------------------------------------------------------------------------
        // Assign Bounty Manager Roles
        //--------------------------------------------------------------------------

        // we authorize the Admin to create  bounties
        bountyClient.grantModuleRole(
            bountyClient.BOUNTY_ISSUER_ROLE(), address(orchestratorAdmin)
        );

        // we authorize the manager to verify bounty claims
        bountyClient.grantModuleRole(
            bountyClient.VERIFIER_ROLE(), bountyVerifier
        );

        // we authorize the bountySubmitter to submit bounty claims
        bountyClient.grantModuleRole(
            bountyClient.CLAIMANT_ROLE(), address(bountySubmitter)
        );

        // Since we deploy the orchestrator, with address(this) as admin,
        // we now assign them to two external addresses. In production these will be directly set on deployment.

        // we grant admin role to adminAddress
        bytes32 adminRole = authorizer.getAdminRole();
        authorizer.grantRole(adminRole, address(orchestratorAdmin));
        authorizer.renounceRole(adminRole, address(this));
        assertTrue(authorizer.hasRole(adminRole, orchestratorAdmin));
        assertEq(authorizer.getRoleMemberCount(adminRole), 1);

        //--------------------------------------------------------------------------
        // Set up seed deposit and initial deposit by users
        //--------------------------------------------------------------------------

        uint initialDeposit = 10e18;
        token.mint(address(this), initialDeposit);
        token.approve(address(fundingManager), initialDeposit);
        fundingManager.deposit(initialDeposit);

        address funder1 = makeAddr("funder1");
        token.mint(funder1, 1000e18);

        vm.startPrank(funder1);
        {
            token.approve(address(fundingManager), 1000e18);
            fundingManager.deposit(1000e18);
        }
        vm.stopPrank();

        //--------------------------------------------------------------------------
        // Create bounty
        //--------------------------------------------------------------------------

        // Bounty details
        uint minimumPayoutAmount = 100e18;
        uint maximumPayoutAmount = 500e18;
        bytes memory details = "This is a test bounty";

        vm.prank(orchestratorAdmin);
        uint bountyId = bountyClient.addBounty(
            minimumPayoutAmount, maximumPayoutAmount, details
        );

        // check that the bounty was created
        PR_IBountyClient.Bounty memory bounty =
            bountyClient.getBountyInformation(1);
        assertEq(bounty.minimumPayoutAmount, minimumPayoutAmount);
        assertEq(bounty.maximumPayoutAmount, maximumPayoutAmount);
        assertEq(bounty.details, details);

        //--------------------------------------------------------------------------
        // Worker submits bounty
        //--------------------------------------------------------------------------
        vm.startPrank(bountySubmitter);
        PR_IBountyClient.Contributor memory BOB =
            PR_IBountyClient.Contributor(bountySubmitter, 200e18);

        PR_IBountyClient.Contributor[] memory contribs =
            new PR_IBountyClient.Contributor[](1);
        contribs[0] = BOB;

        uint claimId = bountyClient.addClaim(
            bountyId, contribs, "This is a test submission"
        );

        vm.stopPrank();

        //--------------------------------------------------------------------------
        // Manager verifies bounty claim
        //--------------------------------------------------------------------------
        vm.prank(bountyVerifier);
        bountyClient.verifyClaim(claimId, contribs);
    }
}
