// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.0;

// Internal Dependencies
import {
    E2ETest,
    CP_ICoordinatorFactory,
    CP_IWorkflowCoordinator,
    CP_ModuleFactory
} from "test/e2e/E2ETest.sol";

// SuT
import {
    CP_IWorkflowCoordinator,
    CP_WorkflowCoordinator
} from "@cp/CP_WorkflowCoordinator.sol";

// Modules that are used in this E2E test
import {PR_IPaymentProcessor} from "@pr/interfaces/PR_IPaymentProcessor.sol";
import {VM_IVaultManager} from "@vm/interfaces/VM_IVaultManager.sol";
import {AG_IAuthorizer} from "@ag/interfaces/AG_IAuthorizer.sol";
import {PR_IBountyClient, PR_BountyClient} from "@pr/PR_BountyClient.sol";

// Beacon
import {CP_Beacon} from "@cp/CP_Beacon.sol";

/**
 * e2e PoC test to show how to create a new orchestrator via the {CP_CoordinatorFactory}.
 */
contract OrchestratorE2E is E2ETest {
    // Module Configurations for the current E2E test. Should be filled during setUp() call.
    CP_ICoordinatorFactory.ModuleConfig[] moduleConfigurations;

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

        // We also set up the PR_BountyClient, even though we'll add it later
        setUpBountyClient();
    }

    // We're adding and removing a Module during the lifetime of the orchestrator
    function testManageModulesLiveOnOrchestrator() public {
        // address(this) creates a new orchestrator.
        CP_ICoordinatorFactory.WorkflowConfig memory workflowConfig =
            CP_ICoordinatorFactory.WorkflowConfig({
                independentUpdates: false, independentUpdateAdmin: address(0)
            });

        CP_IWorkflowCoordinator orchestrator =
            _create_E2E_Orchestrator(workflowConfig, moduleConfigurations);

        uint timelock = CP_WorkflowCoordinator(address(orchestrator))
            .MODULE_UPDATE_TIMELOCK();
        //------------------------------------------------------------------------------------------
        // Adding Module

        uint modulesBefore = orchestrator.modulesSize(); // We store the number of modules the orchestrator has

        // Create the module via the moduleFactory
        address bountyClient = moduleFactory.createAndInitModule(
            metadata_PR_BountyClient, orchestrator, bytes(""), workflowConfig
        );

        orchestrator.initiateAddModuleWithTimelock(bountyClient);
        // skip timelock
        vm.warp(block.timestamp + timelock);

        // Add Module to the orchestrator
        orchestrator.executeAddModule(bountyClient);

        assertEq((modulesBefore + 1), orchestrator.modulesSize()); // The orchestrator now has one more module

        //------------------------------------------------------------------------------------------
        // Removing Module
        orchestrator.initiateRemoveModuleWithTimelock(bountyClient);
        // skip timelock
        vm.warp(block.timestamp + timelock);
        orchestrator.executeRemoveModule(bountyClient);

        assertEq(modulesBefore, orchestrator.modulesSize()); // The orchestrator is back to the original number of modules

        //------------------------------------------------------------------------------------------
        // In case there is a need to replace the  paymentProcessor / fundingManager / authorizer

        // Create the new modules via the moduleFactory
        address newPaymentProcessor = moduleFactory.createAndInitModule(
            metadata_PR_SimplePaymentProcessor,
            orchestrator,
            bytes(""),
            workflowConfig
        );

        address newFundingManager = moduleFactory.createAndInitModule(
            metadata_VM_DepositVault,
            orchestrator,
            abi.encode(address(orchestrator.fundingManager().token())),
            workflowConfig
        );

        address[] memory initialAuthorizedAddresses = new address[](1);
        initialAuthorizedAddresses[0] = address(this);

        address newAuthorizer = moduleFactory.createAndInitModule(
            metadata_AG_Roles,
            orchestrator,
            abi.encode(initialAuthorizedAddresses),
            workflowConfig
        );

        modulesBefore = orchestrator.modulesSize(); // We store the number of modules the orchestrator has

        // We store the original module addresses
        address originalPaymentProcessor =
            address(orchestrator.paymentProcessor());
        address originalFundingManager = address(orchestrator.fundingManager());
        address originalAuthorizer = address(orchestrator.authorizer());

        // Replace the old modules with the new ones
        orchestrator.initiateSetPaymentProcessorWithTimelock(
            PR_IPaymentProcessor(newPaymentProcessor)
        );
        vm.warp(block.timestamp + timelock);

        orchestrator.executeSetPaymentProcessor(
            PR_IPaymentProcessor(newPaymentProcessor)
        );
        orchestrator.initiateSetFundingManagerWithTimelock(
            VM_IVaultManager(newFundingManager)
        );
        vm.warp(block.timestamp + timelock);

        orchestrator.executeSetFundingManager(
            VM_IVaultManager(newFundingManager)
        );
        orchestrator.initiateSetAuthorizerWithTimelock(
            AG_IAuthorizer(newAuthorizer)
        );
        vm.warp(block.timestamp + timelock);

        orchestrator.executeSetAuthorizer(AG_IAuthorizer(newAuthorizer));

        // Assert post-state
        assertEq(modulesBefore, orchestrator.modulesSize()); // The orchestrator is back to the original number of modules

        assertEq(newPaymentProcessor, address(orchestrator.paymentProcessor()));
        assertEq(newFundingManager, address(orchestrator.fundingManager()));
        assertEq(newAuthorizer, address(orchestrator.authorizer()));

        assertFalse(orchestrator.isModule(originalPaymentProcessor));
        assertFalse(orchestrator.isModule(originalFundingManager));
        assertFalse(orchestrator.isModule(originalAuthorizer));
    }
}
