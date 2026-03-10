// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.0;

// Internal Dependencies
import {
    E2ETest,
    CP_ICoordinatorFactory,
    CP_IWorkflowCoordinator
} from "test/e2e/E2ETest.sol";

// Modules that are used in this E2E test
import {AG_Roles} from "@ag/AG_Roles.sol";
import {PR_BountyClient, PR_IBountyClient} from "@pr/PR_BountyClient.sol";

// SuT
import {AG_Voting, AG_IVoting} from "@ag/AG_Voting.sol";

contract VotingRoleManagerE2E is E2ETest {
    // Module Configurations for the current E2E test. Should be filled during setUp() call.
    CP_ICoordinatorFactory.ModuleConfig[] moduleConfigurations;

    // E2E Test Variables
    address voter1 = makeAddr("voter1");
    address voter2 = makeAddr("voter2");
    address voter3 = makeAddr("voter3");
    address[] initialVoters = [voter1, voter2, voter3];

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
        setUpTokenGatedRoleAuthorizer();
        moduleConfigurations.push(
            CP_ICoordinatorFactory.ModuleConfig(
                metadata_AG_TokenGatedRoles, abi.encode(address(this))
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

        setUpVotingRoles();
        moduleConfigurations.push(
            CP_ICoordinatorFactory.ModuleConfig(
                metadata_AG_Voting, abi.encode(initialVoters, 2, 3 days)
            )
        );
    }

    function test_e2e_VotingRoles() public {
        //--------------------------------------------------------------------------
        // CP_WorkflowCoordinator Initialization
        //--------------------------------------------------------------------------
        CP_ICoordinatorFactory.WorkflowConfig memory workflowConfig =
            CP_ICoordinatorFactory.WorkflowConfig({
                independentUpdates: false, independentUpdateAdmin: address(0)
            });

        CP_IWorkflowCoordinator orchestrator =
            _create_E2E_Orchestrator(workflowConfig, moduleConfigurations);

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

        // Find AG_Voting
        AG_Voting votingRoles;

        for (uint i; i < modulesList.length; ++i) {
            try AG_IVoting(modulesList[i]).isVoter(address(0)) returns (bool) {
                votingRoles = AG_Voting(modulesList[i]);
                break;
            } catch {
                continue;
            }
        }

        // We make the governor the only admin
        bytes32 adminRole = authorizer.getAdminRole();
        authorizer.grantRole(adminRole, address(votingRoles));

        // we authorize governance to create  bounties
        bountyClient.grantModuleRole(
            bountyClient.BOUNTY_ISSUER_ROLE(), address(votingRoles)
        );

        // By having address(this) renounce the Admin Role, all changes from now on need to go through the AG_Voting
        authorizer.renounceRole(adminRole, address(this));

        //--------------------------------------------------------------------------
        // Set up Vote to create Bounty
        //--------------------------------------------------------------------------

        // Bounty details
        uint minimumPayoutAmount = 100e18;
        uint maximumPayoutAmount = 500e18;
        bytes memory details = "This is a test bounty";

        // voter 1 sets up vote to create bounty
        vm.prank(voter1);
        bytes32 motionId = votingRoles.createMotion(
            address(bountyClient),
            abi.encodeWithSelector(
                PR_IBountyClient.addBounty.selector,
                minimumPayoutAmount,
                maximumPayoutAmount,
                details
            )
        );

        vm.warp(block.timestamp + 2);

        //--------------------------------------------------------------------------
        // Vote happens
        //--------------------------------------------------------------------------
        vm.prank(voter1);
        votingRoles.castVote(motionId, 0);
        vm.prank(voter2);
        votingRoles.castVote(motionId, 0);
        vm.prank(voter3);
        votingRoles.castVote(motionId, 0);

        vm.warp(block.timestamp + 3 days);
        //--------------------------------------------------------------------------
        // Execute Vote
        //--------------------------------------------------------------------------
        vm.prank(voter1);
        votingRoles.executeMotion(motionId);

        vm.warp(block.timestamp + 2);

        // check that the bounty was created
        PR_IBountyClient.Bounty memory bounty =
            bountyClient.getBountyInformation(1);
        assertEq(bounty.minimumPayoutAmount, minimumPayoutAmount);
        assertEq(bounty.maximumPayoutAmount, maximumPayoutAmount);
        assertEq(bounty.details, details);
    }

    function _getMotionExecutionResult(AG_Voting votingRoles, bytes32 motionId)
        internal
        view
        returns (bool, bytes memory)
    {
        (
            , // address _addr
            , // bytes memory _act
            , // uint _start
            , // uint _end
            , // uint _threshold
            , // uint _for
            , // uint _against
            , // uint _abstain
            , // uint _excAt
            bool _excRes,
            bytes memory _excData
        ) = votingRoles.motions(motionId);

        return (_excRes, _excData);
    }
}
