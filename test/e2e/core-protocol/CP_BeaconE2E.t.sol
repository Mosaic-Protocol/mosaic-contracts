// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.0;

import "forge-std/Test.sol";
// Internal Dependencies
import {
    E2ETest,
    CP_ICoordinatorFactory,
    CP_IWorkflowCoordinator,
    CP_ModuleFactory
} from "test/e2e/E2ETest.sol";
import {
    CP_IModuleFactory,
    CP_IModule
} from "@cp/interfaces/CP_IModuleFactory.sol";

import {CP_Beacon} from "@cp/CP_Beacon.sol";

import {CP_TransactionReverter} from "@cp/CP_TransactionReverter.sol";

// Internal Libraries
import {L_Metadata} from "@lib/L_Metadata.sol";

// Mocks
import {
    CP_IModuleImplementationMock
} from "test/mocks/core-protocol/CP_IModuleImplementationMock.sol";
import {
    CP_ModuleImplementationV1Mock
} from "test/mocks/core-protocol/CP_ModuleImplementationV1Mock.sol";
import {
    CP_ModuleImplementationV2Mock
} from "test/mocks/core-protocol/CP_ModuleImplementationV2Mock.sol";

contract InverterBeaconE2E is E2ETest {
    // Mocks
    CP_ModuleImplementationV1Mock moduleImpl1;
    CP_ModuleImplementationV2Mock moduleImpl2;
    CP_Beacon beacon;

    // Mock Metadata
    uint constant MAJOR_VERSION = 1;
    uint constant MINOR_VERSION = 0;
    uint constant PATCH_VERSION = 0;
    string constant URL = "https://github.com/organization/module";
    string constant TITLE = "Module";

    CP_IModule.Metadata DATA = CP_IModule.Metadata(
        MAJOR_VERSION, MINOR_VERSION, PATCH_VERSION, URL, TITLE
    );

    // Module Configurations for the current E2E test. Should be filled during setUp() call.
    CP_ICoordinatorFactory.ModuleConfig[] moduleConfigurations;

    // E2E Test Variables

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

        //--------------------------------------------------------------------------
        // Beacon added to factory

        // Deploy module implementations.
        moduleImpl1 = new CP_ModuleImplementationV1Mock();
        moduleImpl2 = new CP_ModuleImplementationV2Mock();

        // Deploy module beacons.

        beacon = new CP_Beacon(
            moduleFactory.reverter(),
            address(gov), // The governor contract will be the owner of the beacon
            MAJOR_VERSION,
            address(moduleImpl1),
            MINOR_VERSION,
            PATCH_VERSION
        );

        // Register modules at moduleFactory.
        vm.prank(teamMultisig);
        gov.registerMetadataInModuleFactory(DATA, CP_Beacon(beacon));

        // Add new Beacon to this moduleConfiguration
        moduleConfigurations.push(
            CP_ICoordinatorFactory.ModuleConfig(DATA, bytes(""))
        );
    }

    //--------------------------------------------------------------------------
    // Tests: CP_Beacon Upgrades

    function test_e2e_InverterBeaconUpgrade() public {
        //--------------------------------------------------------------------------
        // CP_WorkflowCoordinator Initialization
        //--------------------------------------------------------------------------

        CP_ICoordinatorFactory.WorkflowConfig memory workflowConfig =
            CP_ICoordinatorFactory.WorkflowConfig({
                independentUpdates: false, independentUpdateAdmin: address(0)
            });

        CP_IWorkflowCoordinator orchestrator =
            _create_E2E_Orchestrator(workflowConfig, moduleConfigurations);

        //--------------------------------------------------------------------------
        // Module E2E Test
        //--------------------------------------------------------------------------

        // Find Implementation
        CP_IModuleImplementationMock moduleMock;

        // Get all Modules
        address[] memory modulesList = orchestrator.listModules();
        for (uint i; i < modulesList.length; ++i) {
            // Find the one that can fulfill the IMetadataFunction
            try CP_IModuleImplementationMock(modulesList[i])
                .getMockVersion() returns (
                uint
            ) {
                moduleMock = CP_IModuleImplementationMock(modulesList[i]);
                break;
            } catch {
                continue;
            }
        }

        // Check that the version is 1 as implemented in the CP_ModuleImplementationV1Mock
        assertEq(moduleMock.getMockVersion(), 1);

        // Upgrade beacon to point to the Version 2 implementation.
        vm.prank(address(gov));
        beacon.upgradeTo(
            address(moduleImpl2), MINOR_VERSION + 1, PATCH_VERSION, false
        );

        // Check that after the update
        assertEq(moduleMock.getMockVersion(), 2);
    }

    function test_e2e_InverterBeaconShutdown() public {
        //--------------------------------------------------------------------------
        // CP_WorkflowCoordinator Initialization
        //--------------------------------------------------------------------------

        CP_ICoordinatorFactory.WorkflowConfig memory workflowConfig =
            CP_ICoordinatorFactory.WorkflowConfig({
                independentUpdates: false, independentUpdateAdmin: address(0)
            });

        CP_IWorkflowCoordinator orchestrator =
            _create_E2E_Orchestrator(workflowConfig, moduleConfigurations);
        //--------------------------------------------------------------------------
        // Module E2E Test
        //--------------------------------------------------------------------------

        // Find Implementation
        CP_IModuleImplementationMock moduleMock;

        // Get all Modules
        address[] memory modulesList = orchestrator.listModules();
        for (uint i; i < modulesList.length; ++i) {
            // Find the one that can fulfill the IMetadataFunction
            try CP_IModuleImplementationMock(modulesList[i])
                .getMockVersion() returns (
                uint
            ) {
                moduleMock = CP_IModuleImplementationMock(modulesList[i]);
                break;
            } catch {
                continue;
            }
        }

        // Check that the Call of the implementation still works
        assertEq(moduleMock.getMockVersion(), 1);

        // Simulate Emergency by implementing shut-down
        vm.prank(address(gov));
        beacon.shutDownImplementation();

        // The call to the implementation should fail
        vm.expectRevert(
            CP_TransactionReverter.MosaicReverter__ContractPaused.selector
        );

        CP_IModuleImplementationMock(moduleMock).getMockVersion();

        // Reverse shut-down
        vm.prank(address(gov));
        beacon.restartImplementation();

        // Check that the Call of the implementation works again
        assertEq(moduleMock.getMockVersion(), 1);

        // Lets do a upgrade that overrides the shutdown
        // First shut-down
        vm.prank(address(gov));
        beacon.shutDownImplementation();

        // Upgrade beacon to point to the Version 2 implementation.
        vm.prank(address(gov));
        beacon.upgradeTo(
            address(moduleImpl2),
            MINOR_VERSION + 1,
            PATCH_VERSION,
            true // Set override shutdown to true, which should result in reversing the shutdown
        );

        // Check that the Call of the implementation works again and is properly upgraded
        assertEq(moduleMock.getMockVersion(), 2);
    }

    //--------------------------------------------------------------------------
    // Internal Helper Functions

    function _assumeValidMetadata(CP_IModule.Metadata memory metadata)
        public
        pure
    {
        vm.assume(L_Metadata.isValid(metadata));
    }

    function _assumeValidOrchestrator(address orchestrator) internal pure {
        vm.assume(orchestrator != address(0));
    }
}
