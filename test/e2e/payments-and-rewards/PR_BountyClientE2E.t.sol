// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.0;

// Internal Dependencies
import {
    E2ETest,
    CP_ICoordinatorFactory,
    CP_IWorkflowCoordinator
} from "test/e2e/E2ETest.sol";

// SuT
import {PR_BountyClient, PR_IBountyClient} from "@pr/PR_BountyClient.sol";
import {VM_DepositVault} from "@vm/VM_DepositVault.sol";
import {
    ERC165Upgradeable
} from "@oz-up/utils/introspection/ERC165Upgradeable.sol";

contract BountyClientE2E is E2ETest {
    // Module Configurations for the current E2E test. Should be filled during setUp() call.
    CP_ICoordinatorFactory.ModuleConfig[] moduleConfigurations;

    address bountyAdmin = makeAddr("bountyAdmin");
    address claimAdmin = makeAddr("claimAdmin");
    address verifyAdmin = makeAddr("verifyAdmin");

    // Let's create a list of contributors
    address contributor1 = makeAddr("contributor 1");
    address contributor2 = makeAddr("contributor 2");
    address contributor3 = makeAddr("contributor 3");

    // Constants
    uint constant _SENTINEL = type(uint).max;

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

    function test_e2e_BountyClientLifecycle() public {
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

        PR_BountyClient bountyClient;

        address[] memory modulesList = orchestrator.listModules();
        for (uint i; i < modulesList.length; ++i) {
            if (ERC165Upgradeable(modulesList[i])
                    .supportsInterface(type(PR_IBountyClient).interfaceId)) {
                bountyClient = PR_BountyClient(modulesList[i]);
                break;
            }
        }

        // we authorize the deployer of the orchestrator as the bounty admin
        bountyClient.grantModuleRole(
            bountyClient.BOUNTY_ISSUER_ROLE(), address(this)
        );
        // Funders deposit funds

        // IMPORTANT
        // =========
        // Due to how the underlying rebase mechanism works, it is necessary
        // to always have some amount of tokens in the orchestrator.
        // It's best, if the owner deposits them right after deployment.
        uint initialDeposit = 10e18;
        token.mint(address(this), initialDeposit);
        token.approve(address(fundingManager), initialDeposit);
        fundingManager.deposit(initialDeposit);

        // Seeing this great working on the orchestrator, funder1 decides to fund
        // the orchestrator with 1k of tokens.
        address funder1 = makeAddr("funder1");

        token.mint(funder1, 1000e18);

        vm.startPrank(funder1);
        {
            token.approve(address(fundingManager), 1000e18);
            fundingManager.deposit(1000e18);
        }
        vm.stopPrank();

        // Owner sets up bounty
        uint minimumPayoutAmount = 100e18;
        uint maximumPayoutAmount = 500e18;
        bytes memory details = "This is a test bounty";

        uint bountyId = bountyClient.addBounty(
            minimumPayoutAmount, maximumPayoutAmount, details
        );

        // Workers submit bounty
        PR_IBountyClient.Contributor memory contrib1 =
            PR_IBountyClient.Contributor(address(0xA11CE), 150e18);
        PR_IBountyClient.Contributor memory contrib2 =
            PR_IBountyClient.Contributor(address(0xb0b), 150e18);

        // auth.setIsAuthorized(address(0xA11CE), true);
        bountyClient.grantModuleRole(
            bountyClient.CLAIMANT_ROLE(), address(0xA11CE)
        );

        PR_IBountyClient.Contributor[] memory contribs =
            new PR_IBountyClient.Contributor[](2);
        contribs[0] = contrib1;
        contribs[1] = contrib2;

        bytes memory claimDetails = "This is a test submission";

        vm.prank(address(0xA11CE));
        uint claimId = bountyClient.addClaim(bountyId, contribs, claimDetails);

        // Verifiers approve claim

        address verifier1 = makeAddr("verifier 1");

        // auth.setIsAuthorized(verifier1, true);
        bountyClient.grantModuleRole(bountyClient.VERIFIER_ROLE(), verifier1);

        vm.prank(verifier1);
        bountyClient.verifyClaim(claimId, contribs);

        // Bounty has been paid out
        assertEq(token.balanceOf(contrib1.addr), 150e18);
        assertEq(token.balanceOf(contrib2.addr), 150e18);

        // Lets create another Claim for the same bounty
        vm.prank(address(0xA11CE));
        claimId = bountyClient.addClaim(bountyId, contribs, claimDetails);

        // Verifiers approve claim
        vm.prank(verifier1);
        bountyClient.verifyClaim(claimId, contribs);

        // Bounty has been paid out
        assertEq(token.balanceOf(contrib1.addr), 2 * 150e18);
        assertEq(token.balanceOf(contrib2.addr), 2 * 150e18);
    }
}
