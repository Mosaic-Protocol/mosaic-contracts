// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

import "forge-std/Test.sol";

// Internal Dependencies
import {CP_ModuleFactory} from "@cp/CP_ModuleFactory.sol";

// Internal Libraries
import {L_Metadata} from "@lib/L_Metadata.sol";

// Internal Interfaces
import {
    CP_IModuleFactory,
    CP_IModule,
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IModuleFactory.sol";

import {
    CP_ICoordinatorFactory
} from "@cp/interfaces/CP_ICoordinatorFactory.sol";

import {CP_IBeacon} from "@cp/interfaces/CP_IBeacon.sol";

// Mocks
import {
    CP_ModuleImplementationV1Mock
} from "@mocks/core-protocol/CP_ModuleImplementationV1Mock.sol";
import {
    CP_ModuleImplementationV2Mock
} from "@mocks/core-protocol/CP_ModuleImplementationV2Mock.sol";
import {
    CP_BeaconOwnableMock
} from "@mocks/core-protocol/CP_BeaconOwnableMock.sol";
import {
    CP_ProtocolAdminMock
} from "@mocks/core-protocol/CP_ProtocolAdminMock.sol";

// Errors
import {OZErrors} from "@testUtilities/OZErrors.sol";

// External Dependencies
import {Clones} from "@oz/proxy/Clones.sol";
import {Initializable} from "@oz-up/proxy/utils/Initializable.sol";

contract CP_ModuleFactoryTest is Test {
    // SuT
    CP_ModuleFactory factory;

    // Mocks
    CP_ModuleImplementationV1Mock module;
    CP_BeaconOwnableMock beacon;

    address reverter = makeAddr("Reverter");
    address forwarder = makeAddr("forwarder");

    CP_ProtocolAdminMock governor;

    CP_ICoordinatorFactory.WorkflowConfig workflowConfigNoIndependentUpdates =
        CP_ICoordinatorFactory.WorkflowConfig({
            independentUpdates: false, independentUpdateAdmin: address(0)
        });

    //--------------------------------------------------------------------------
    // Events

    /// @notice Event emitted when new beacon registered for metadata.
    event MetadataRegistered(
        CP_IModule.Metadata metadata, CP_IBeacon indexed beacon
    );

    /// @notice Event emitted when new module created for a orchestrator.
    event ModuleCreated(
        address indexed orchestrator,
        address indexed module,
        CP_IModule.Metadata metadata
    );

    event GovernorSet(address indexed governor);

    // Constants
    uint constant MAJOR_VERSION = 1;
    uint constant MINOR_VERSION = 0;
    uint constant PATCH_VERSION = 0;
    string constant URL = "https://github.com/organization/module";
    string constant TITLE = "Payment Processor";

    CP_IModule.Metadata DATA = CP_IModule.Metadata(
        MAJOR_VERSION, MINOR_VERSION, PATCH_VERSION, URL, TITLE
    );

    function setUp() public {
        governor = new CP_ProtocolAdminMock();
        module = new CP_ModuleImplementationV1Mock();
        beacon = new CP_BeaconOwnableMock(address(governor));
        beacon.overrideReverter(reverter);

        address impl = address(new CP_ModuleFactory(reverter, address(0)));
        factory = CP_ModuleFactory(Clones.clone(impl));
        vm.expectEmit(true, false, false, false);
        emit GovernorSet(address(governor));
        factory.init(
            address(governor), new CP_IModule.Metadata[](0), new CP_IBeacon[](0)
        );
    }

    function testDeploymentInvariants() public {
        assertEq(factory.reverter(), reverter);
        // Invariants: Ownable2Step
        assertEq(factory.owner(), address(governor));
        assertEq(factory.pendingOwner(), address(0));
        assertEq(governor.howManyCalls(), 1);
    }

    function testInitForMultipleInitialRegistrations(uint metadataSets) public {
        address impl = address(new CP_ModuleFactory(reverter, address(0)));
        factory = CP_ModuleFactory(Clones.clone(impl));
        metadataSets = bound(metadataSets, 1, 10);

        CP_IModule.Metadata[] memory metadata =
            new CP_IModule.Metadata[](metadataSets);

        CP_IBeacon[] memory beacons = new CP_IBeacon[](metadataSets);

        CP_BeaconOwnableMock beaconI;
        for (uint i = 0; i < metadataSets; i++) {
            metadata[i] = CP_IModule.Metadata(
                i + 1, MINOR_VERSION, PATCH_VERSION, URL, TITLE
            );

            beaconI = new CP_BeaconOwnableMock(address(governor));
            beaconI.overrideReverter(reverter);

            beaconI.overrideImplementation(address(0x1));

            beacons[i] = beaconI;
        }

        factory.init(address(governor), metadata, beacons);

        CP_IBeacon currentBeacon;
        for (uint i = 0; i < metadataSets; i++) {
            (currentBeacon,) = factory.getBeaconAndId(metadata[i]);
            assertEq(address(currentBeacon), address(beacons[i]));
        }
    }

    function testInitFailsForMismatchedArrayLengths(uint number1, uint number2)
        public
    {
        address impl = address(new CP_ModuleFactory(reverter, address(0)));
        factory = CP_ModuleFactory(Clones.clone(impl));
        number1 = bound(number1, 1, 1000);
        number2 = bound(number2, 1, 1000);

        if (number1 != number2) {
            vm.expectRevert(
                CP_IModuleFactory.ModuleFactory__InvalidInitialRegistrationData
                    .selector
            );
        } else {
            vm.expectRevert(
                CP_IModuleFactory.ModuleFactory__InvalidMetadata.selector
            );
        }

        CP_IModule.Metadata[] memory metadata =
            new CP_IModule.Metadata[](number1);
        metadata[0] = CP_IModule.Metadata(
            MAJOR_VERSION, MINOR_VERSION, PATCH_VERSION, URL, ""
        );

        factory.init(address(governor), metadata, new CP_IBeacon[](number2));
    }

    //--------------------------------------------------------------------------
    // Test: registerMetadata

    function testRegisterMetadataOnlyCallableByOwner(address caller) public {
        vm.assume(caller != address(governor));
        vm.assume(caller != forwarder);
        vm.assume(caller != address(0));
        vm.prank(caller);

        vm.expectRevert(
            abi.encodeWithSelector(
                OZErrors.Ownable__UnauthorizedAccount, caller
            )
        );

        factory.registerMetadata(DATA, beacon);
    }

    function testRegisterMetadata(CP_IModule.Metadata memory metadata) public {
        _assumeValidMetadata(metadata);

        beacon.overrideImplementation(address(module));

        vm.expectEmit(true, true, true, true);

        // We emit the event we expect to see.
        emit MetadataRegistered(metadata, beacon);

        vm.prank(address(governor));
        factory.registerMetadata(metadata, beacon);

        CP_IBeacon beaconRegistered;
        (
            beaconRegistered, /*id*/
        ) = factory.getBeaconAndId(metadata);

        assertEq(address(beaconRegistered), address(beacon));
    }

    function testRegisterMetadataFailsIfMetadataInvalid() public {
        // Invalid if url empty.
        vm.expectRevert(
            CP_IModuleFactory.ModuleFactory__InvalidMetadata.selector
        );
        vm.prank(address(governor));
        factory.registerMetadata(
            CP_IModule.Metadata(
                MAJOR_VERSION, MINOR_VERSION, PATCH_VERSION, "", TITLE
            ),
            beacon
        );

        // Invalid if title empty.
        vm.expectRevert(
            CP_IModuleFactory.ModuleFactory__InvalidMetadata.selector
        );
        vm.prank(address(governor));
        factory.registerMetadata(
            CP_IModule.Metadata(
                MAJOR_VERSION, MINOR_VERSION, PATCH_VERSION, URL, ""
            ),
            beacon
        );
    }

    function testRegisterMetadataFailsIfAlreadyRegistered() public {
        beacon.overrideImplementation(address(module));

        CP_BeaconOwnableMock additionalBeacon =
            new CP_BeaconOwnableMock(address(governor));
        additionalBeacon.overrideImplementation(address(module));
        additionalBeacon.overrideReverter(reverter);

        vm.prank(address(governor));
        factory.registerMetadata(DATA, beacon);

        vm.expectRevert(
            CP_IModuleFactory.ModuleFactory__MetadataAlreadyRegistered.selector
        );
        vm.prank(address(governor));
        factory.registerMetadata(DATA, additionalBeacon);
    }

    function testRegisterMetadataFailsIfBeaconsImplementationIsZero() public {
        beacon.overrideImplementation(address(0));

        vm.expectRevert(
            CP_IModuleFactory.ModuleFactory__InvalidMosaicBeacon.selector
        );
        vm.prank(address(governor));
        factory.registerMetadata(DATA, beacon);
    }

    function testRegisterMetadataFailsIfBeaconIsNotOwnedByGovernor() public {
        CP_BeaconOwnableMock notOwnedBeacon =
            new CP_BeaconOwnableMock(address(0x1111111));

        notOwnedBeacon.overrideImplementation(address(0x1));
        notOwnedBeacon.overrideReverter(reverter);

        vm.expectRevert(
            CP_IModuleFactory.ModuleFactory__InvalidMosaicBeacon.selector
        );
        vm.prank(address(governor));
        factory.registerMetadata(DATA, notOwnedBeacon);
    }

    function testRegisterMetadataFailsIfBeaconIsNotLinkedToFactoryReverter(address reverterAddress)
        public
    {
        beacon.overrideReverter(reverterAddress);
        beacon.overrideImplementation(
            address(new CP_ModuleImplementationV2Mock())
        );

        if (reverterAddress != factory.reverter()) {
            vm.expectRevert(
                CP_IModuleFactory.ModuleFactory__InvalidMosaicBeacon.selector
            );
        }
        vm.prank(address(governor));
        factory.registerMetadata(DATA, beacon);
    }

    //--------------------------------------------------------------------------
    // Tests: createModule

    function testCreateAndInitModule(
        CP_ICoordinatorFactory.WorkflowConfig memory workflowConfig,
        CP_IModule.Metadata memory metadata,
        address orchestrator,
        bytes memory configData
    ) public {
        _assumeValidMetadata(metadata);
        _assumeValidOrchestrator(orchestrator);
        _assumeValidWorkflowConfig(workflowConfig);

        beacon.overrideImplementation(address(module));

        // Register CP_ModuleMock for given metadata.
        vm.prank(address(governor));
        factory.registerMetadata(metadata, beacon);

        // Create new module instance.
        CP_IModule newModule = CP_IModule(
            factory.createAndInitModule(
                metadata,
                CP_IWorkflowCoordinator(orchestrator),
                configData,
                workflowConfig
            )
        );

        // Test initialization is not possible anymore
        vm.expectRevert(Initializable.InvalidInitialization.selector);
        CP_ModuleImplementationV1Mock(address(newModule)).initialize(1);

        // Test that metadata was set properly
        assertEq(address(newModule.orchestrator()), address(orchestrator));
        assertEq(newModule.identifier(), L_Metadata.identifier(metadata));
    }

    function testCreateModuleProxy(
        CP_ICoordinatorFactory.WorkflowConfig memory workflowConfig,
        CP_IModule.Metadata memory metadata,
        address orchestrator
    ) public {
        _assumeValidMetadata(metadata);
        _assumeValidOrchestrator(orchestrator);
        _assumeValidWorkflowConfig(workflowConfig);

        beacon.overrideImplementation(address(module));

        // Register CP_ModuleMock for given metadata.
        vm.prank(address(governor));
        factory.registerMetadata(metadata, beacon);

        // Since we don't know the exact address the cloned module will have, we only check that an event of the right type is fired
        vm.expectEmit(true, false, false, false);

        // We emit the event we expect to see.
        emit ModuleCreated(orchestrator, address(0), metadata);

        // Create new module instance.
        CP_IModule newModule = CP_IModule(
            factory.createModuleProxy(
                metadata, CP_IWorkflowCoordinator(orchestrator), workflowConfig
            )
        );

        assertEq(
            factory.getOrchestratorOfProxy(address(newModule)), orchestrator
        );

        // Check for proper Proxy setup

        beacon.overrideImplementation(
            address(new CP_ModuleImplementationV2Mock())
        );

        // Beacon should point to Version 2
        uint expectedValue = 2;

        // If it is independent then the version should have stayed at 1
        if (workflowConfig.independentUpdates) {
            expectedValue = 1;
        }

        assertEq(
            CP_ModuleImplementationV1Mock(address(newModule)).getMockVersion(),
            expectedValue
        );

        // Test initialization is still possible
        CP_ModuleImplementationV1Mock(address(newModule)).initialize(1);
    }

    function testCreateModuleReorgResilience(
        CP_ICoordinatorFactory.WorkflowConfig memory workflowConfig,
        CP_IModule.Metadata memory metadata,
        address orchestrator
    ) public {
        address alice = address(0xA11CE);
        address bob = address(0x606);

        _assumeValidMetadata(metadata);
        _assumeValidOrchestrator(orchestrator);
        _assumeValidWorkflowConfig(workflowConfig);

        beacon.overrideImplementation(address(module));

        // Register CP_ModuleMock for given metadata.
        vm.prank(address(governor));
        factory.registerMetadata(metadata, beacon);

        // Create a snapshot to revert to, to simulate a reorg later
        uint snapshot = vm.snapshot();

        // Since we don't know the exact address the cloned module will have, we only check that an event of the right type is fired
        vm.expectEmit(true, false, false, false);

        // We emit the event we expect to see.
        emit ModuleCreated(orchestrator, address(0), metadata);

        CP_IModule originalModule;
        vm.startPrank(alice);
        {
            // Create new module instance.
            originalModule = CP_IModule(
                factory.createModuleProxy(
                    metadata,
                    CP_IWorkflowCoordinator(orchestrator),
                    workflowConfig
                )
            );
        }
        vm.stopPrank();

        assertEq(
            factory.getOrchestratorOfProxy(address(originalModule)),
            orchestrator
        );

        // Store the code size of the module before we reorg
        uint sizePreReorg;
        assembly {
            sizePreReorg := extcodesize(originalModule)
        }

        // Simulate reorg, revert to snapshot before the creation of the
        // module.
        vm.revertTo(snapshot);

        // Store the code size of the module after we reorg
        uint sizePostReorg;
        assembly {
            sizePostReorg := extcodesize(originalModule)
        }

        // Check whether the contracts actually disappeared, just to be safe
        assertNotEq(sizePreReorg, sizePostReorg);
        assertEq(sizePostReorg, 0);

        // Since we don't know the exact address the cloned module will have, we only check that an event of the right type is fired
        vm.expectEmit(true, false, false, false);

        // We emit the event we expect to see.
        emit ModuleCreated(orchestrator, address(0), metadata);

        CP_IModule redeployedModule_bob;
        vm.startPrank(bob);
        {
            // Create new module instance.
            redeployedModule_bob = CP_IModule(
                factory.createModuleProxy(
                    metadata,
                    CP_IWorkflowCoordinator(orchestrator),
                    workflowConfig
                )
            );
        }
        vm.stopPrank();

        // Address shouldn't match the original one, as create2 is based on
        // the msgSender, which isn't Alice here
        assertNotEq(address(originalModule), address(redeployedModule_bob));

        // Since we don't know the exact address the cloned module will have, we only check that an event of the right type is fired
        vm.expectEmit(true, false, false, false);

        // We emit the event we expect to see.
        emit ModuleCreated(orchestrator, address(0), metadata);

        CP_IModule redeployedModule_alice;
        vm.startPrank(alice);
        {
            // Create new module instance.
            redeployedModule_alice = CP_IModule(
                factory.createModuleProxy(
                    metadata,
                    CP_IWorkflowCoordinator(orchestrator),
                    workflowConfig
                )
            );
        }
        vm.stopPrank();

        // The address of the original deployment matches the one of this
        // new deployment, even with someone else doing the same deployment.
        // -> success!
        assertEq(address(originalModule), address(redeployedModule_alice));
    }

    function testCreateModuleFailsIfMetadataUnregistered(
        CP_IModule.Metadata memory metadata,
        address orchestrator,
        bytes memory configData
    ) public {
        _assumeValidMetadata(metadata);
        _assumeValidOrchestrator(orchestrator);

        vm.expectRevert(
            CP_IModuleFactory.ModuleFactory__UnregisteredMetadata.selector
        );
        factory.createAndInitModule(
            metadata,
            CP_IWorkflowCoordinator(orchestrator),
            configData,
            workflowConfigNoIndependentUpdates
        );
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

    function _assumeValidWorkflowConfig(
        CP_ICoordinatorFactory.WorkflowConfig memory workflowConfig
    ) internal view {
        if (workflowConfig.independentUpdates) {
            vm.assume(workflowConfig.independentUpdateAdmin != address(0));
            vm.assume(
                address(workflowConfig.independentUpdateAdmin).code.length == 0
            );
        }
    }
}
