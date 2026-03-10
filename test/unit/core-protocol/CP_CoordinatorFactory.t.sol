// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

import "forge-std/Test.sol";

// Internal Dependencies
import {CP_CoordinatorFactory} from "@cp/CP_CoordinatorFactory.sol";

// External Interfaces
import {IERC20} from "@oz/token/ERC20/IERC20.sol";
import {Ownable} from "@oz/access/Ownable.sol";

// Internal Interfaces
import {
    CP_ICoordinatorFactory,
    CP_IModule,
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_ICoordinatorFactory.sol";

import {CP_WorkflowCoordinator} from "@cp/CP_WorkflowCoordinator.sol";

// Mocks
import {
    CP_ModuleImplementationV1Mock
} from "@mocks/core-protocol/CP_ModuleImplementationV1Mock.sol";
import {
    CP_ModuleFactoryMock
} from "@mocks/core-protocol/CP_ModuleFactoryMock.sol";
import {ERC20Mock} from "@mocks/token/ERC20Mock.sol";

import {
    CP_BeaconOwnableMock
} from "@mocks/core-protocol/CP_BeaconOwnableMock.sol";

// External Dependencies
import {Clones} from "@oz/proxy/Clones.sol";

// Errors
import {OZErrors} from "@testUtilities/OZErrors.sol";

contract CP_CoordinatorFactoryTest is Test {
    // SuT
    CP_CoordinatorFactory factory;

    CP_WorkflowCoordinator target;

    CP_BeaconOwnableMock beacon;

    address governanceContract = makeAddr("GovernorContract");

    //--------------------------------------------------------------------------
    // Events

    /// @notice Event emitted when a new orchestrator is created.
    /// @param  orchestratorId The id of the orchestrator.
    /// @param  orchestratorAddress The address of the orchestrator.
    event OrchestratorCreated(
        uint indexed orchestratorId, address indexed orchestratorAddress
    );
    event OrchestratorFactoryInitialized(
        address indexed beacon, address indexed moduleFactory
    );

    // Mocks
    CP_ModuleFactoryMock moduleFactory;

    // Metadata
    CP_ICoordinatorFactory.WorkflowConfig workflowConfigNoIndependentUpdates =
        CP_ICoordinatorFactory.WorkflowConfig({
            independentUpdates: false, independentUpdateAdmin: address(0)
        });

    CP_ICoordinatorFactory.ModuleConfig fundingManagerConfig =
        CP_ICoordinatorFactory.ModuleConfig(
            CP_IModule.Metadata(
                1, 0, 0, "https://fundingmanager.com", "FundingManager"
            ),
            bytes("data")
        );

    CP_ICoordinatorFactory.ModuleConfig authorizerConfig =
        CP_ICoordinatorFactory.ModuleConfig(
            CP_IModule.Metadata(
                1, 0, 0, "https://authorizer.com", "Authorizer"
            ),
            abi.encode(address(this), address(this))
        );

    CP_ICoordinatorFactory.ModuleConfig paymentProcessorConfig =
        CP_ICoordinatorFactory.ModuleConfig(
            CP_IModule.Metadata(
                1,
                1,
                0,
                "https://paymentprocessor.com",
                "PR_SimplePaymentProcessor"
            ),
            bytes("data")
        );

    CP_ICoordinatorFactory.ModuleConfig moduleConfig =
        CP_ICoordinatorFactory.ModuleConfig(
            CP_IModule.Metadata(1, 0, 0, "https://module.com", "CP_Module"),
            bytes("")
        );

    function setUp() public {
        moduleFactory = new CP_ModuleFactoryMock();

        target = new CP_WorkflowCoordinator(address(0));

        beacon = new CP_BeaconOwnableMock(governanceContract);
        beacon.overrideImplementation(address(target));

        address impl = address(new CP_CoordinatorFactory(address(0)));
        factory = CP_CoordinatorFactory(Clones.clone(impl));
        vm.expectEmit(true, false, false, false);
        emit OrchestratorFactoryInitialized(
            address(beacon), address(moduleFactory)
        );
        factory.init(moduleFactory.governor(), beacon, address(moduleFactory));
    }

    function testValidOrchestratorId(uint getId, uint orchestratorsCreated)
        public
    {
        // Note to stay reasonable
        orchestratorsCreated = bound(orchestratorsCreated, 0, 50);

        for (uint i = 0; i < orchestratorsCreated; ++i) {
            _deployOrchestrator();
        }

        if (getId > orchestratorsCreated) {
            vm.expectRevert(
                CP_ICoordinatorFactory.OrchestratorFactory__InvalidId.selector
            );
        }
        factory.getOrchestratorByID(getId);
    }

    function testDeploymentInvariants() public {
        assertEq(address(factory.beacon()), address(beacon));
        assertEq(factory.moduleFactory(), address(moduleFactory));
    }

    function testCreateOrchestrator(
        CP_ICoordinatorFactory.WorkflowConfig memory workflowConfig,
        uint modulesLen
    ) public {
        _assumeValidWorkflowConfig(workflowConfig);
        // Note to stay reasonable
        modulesLen = bound(modulesLen, 0, 50);

        // Create optional ModuleConfig instances.
        CP_ICoordinatorFactory.ModuleConfig[] memory moduleConfigs =
            new CP_ICoordinatorFactory.ModuleConfig[](modulesLen);
        for (uint i; i < modulesLen; ++i) {
            moduleConfigs[i] = moduleConfig;
        }

        vm.expectEmit(true, false, false, false);
        emit OrchestratorCreated(1, address(0)); // Since we don't know the address of the orchestrator

        // Deploy CP_WorkflowCoordinator with id=1
        CP_IWorkflowCoordinator orchestrator = factory.createOrchestrator(
            workflowConfig,
            fundingManagerConfig,
            authorizerConfig,
            paymentProcessorConfig,
            moduleConfigs
        );

        // Check that workflowConfig was properly forwarded
        (bool independentUpdates, address independentUpdateProxyAdmin) =
            moduleFactory.givenWorkflowConfig();

        assertEq(workflowConfig.independentUpdates, independentUpdates);
        if (workflowConfig.independentUpdates) {
            address independentUpdateAdmin =
                Ownable(independentUpdateProxyAdmin).owner();
            assertEq(
                workflowConfig.independentUpdateAdmin, independentUpdateAdmin
            );
        }

        // Check that orchestrator's strorage correctly initialized.
        assertEq(orchestrator.orchestratorId(), 1);
        assertTrue(address(orchestrator.authorizer()) != address(0));
        assertTrue(address(orchestrator.paymentProcessor()) != address(0));
        assertTrue(address(orchestrator.governor()) == moduleFactory.governor());

        // Module size should be the 3 enforced contracts + whatever is in the module config
        assertEq(orchestrator.modulesSize(), 3 + moduleConfigs.length);

        vm.expectEmit(true, false, false, false);
        emit OrchestratorCreated(2, address(0)); // since we don't know the address of the orchestrator

        // Deploy CP_WorkflowCoordinator with id=2
        orchestrator = factory.createOrchestrator(
            workflowConfig,
            fundingManagerConfig,
            authorizerConfig,
            paymentProcessorConfig,
            moduleConfigs
        );
        // Only check that orchestrator's id is correct.
        assertEq(orchestrator.orchestratorId(), 2);

        // check that orchestratorFactory idCounter is correct.
        assertEq(factory.getOrchestratorIDCounter(), 2);

        // Check for proper Proxy setup

        beacon.overrideImplementation(
            address(new CP_ModuleImplementationV1Mock())
        );

        // If it is independent then the beacon change should not be represented
        if (workflowConfig.independentUpdates) {
            vm.expectRevert();
            CP_ModuleImplementationV1Mock(address(orchestrator))
                .getMockVersion();

            assertEq(orchestrator.orchestratorId(), 2);
        } else {
            assertEq(
                CP_ModuleImplementationV1Mock(address(orchestrator))
                    .getMockVersion(),
                1
            );
            vm.expectRevert();
            orchestrator.orchestratorId();
        }
    }

    function testOrchestratorMapping(uint orchestratorAmount) public {
        // Note to stay reasonable
        orchestratorAmount = bound(orchestratorAmount, 0, 50);

        for (uint i = 1; i < orchestratorAmount; ++i) {
            address orchestrator = _deployOrchestrator();
            assertEq(orchestrator, factory.getOrchestratorByID(i));
        }
    }

    function testCreateOrchestratorReorgResilience(
        CP_ICoordinatorFactory.WorkflowConfig memory workflowConfig,
        uint modulesLen
    ) public {
        address alice = address(0xA11CE);
        address bob = address(0x606);

        _assumeValidWorkflowConfig(workflowConfig);
        // Note to stay reasonable
        modulesLen = bound(modulesLen, 0, 50);

        // Create optional ModuleConfig instances.
        CP_ICoordinatorFactory.ModuleConfig[] memory moduleConfigs =
            new CP_ICoordinatorFactory.ModuleConfig[](modulesLen);
        for (uint i; i < modulesLen; ++i) {
            moduleConfigs[i] = moduleConfig;
        }

        // Create a snapshot to revert to, to simulate a reorg later
        uint snapshot = vm.snapshot();

        vm.expectEmit(true, false, false, false);
        emit OrchestratorCreated(1, address(0));

        // Alice deploys original orchestrator
        CP_IWorkflowCoordinator orchestrator;
        vm.startPrank(alice);
        {
            orchestrator = factory.createOrchestrator(
                workflowConfig,
                fundingManagerConfig,
                authorizerConfig,
                paymentProcessorConfig,
                moduleConfigs
            );
        }
        vm.stopPrank();

        // Check that orchestrator's strorage correctly initialized.
        assertEq(orchestrator.orchestratorId(), 1);
        assertTrue(address(orchestrator.authorizer()) != address(0));
        assertTrue(address(orchestrator.paymentProcessor()) != address(0));
        assertTrue(address(orchestrator.governor()) == moduleFactory.governor());

        // Module size should be the 3 enforced contracts + whatever is in the module config
        assertEq(orchestrator.modulesSize(), 3 + moduleConfigs.length);

        // Store the code size of the orchestrator before we reorg
        uint sizePreReorg;
        assembly {
            sizePreReorg := extcodesize(orchestrator)
        }

        // Simulate reorg, revert to snapshot before the creation of the
        // Orchestrator with id 1.
        vm.revertTo(snapshot);

        // Store the code size of the orchestrator after we reorg
        uint sizePostReorg;
        assembly {
            sizePostReorg := extcodesize(orchestrator)
        }

        // Check whether the contracts actually disappeared, just to be safe
        assertNotEq(sizePreReorg, sizePostReorg);
        assertEq(sizePostReorg, 0);

        // Simulate someone else deploying the workflow with the same exact input
        // after the reorg
        vm.expectEmit(true, false, false, false);
        emit OrchestratorCreated(1, address(0));
        CP_IWorkflowCoordinator orchestrator_retry_bob;
        vm.startPrank(bob);
        {
            orchestrator_retry_bob = factory.createOrchestrator(
                workflowConfig,
                fundingManagerConfig,
                authorizerConfig,
                paymentProcessorConfig,
                moduleConfigs
            );
        }
        vm.stopPrank();

        // Address shouldn't match the original one, as create2 is based on
        // the msgSender, which isn't Alice here
        assertNotEq(address(orchestrator), address(orchestrator_retry_bob));

        // Now Alice deploys the workflow again, after the reorg
        vm.expectEmit(true, false, false, false);
        emit OrchestratorCreated(2, address(0));
        CP_IWorkflowCoordinator orchestrator_retry_alice;
        vm.startPrank(alice);
        {
            orchestrator_retry_alice = factory.createOrchestrator(
                workflowConfig,
                fundingManagerConfig,
                authorizerConfig,
                paymentProcessorConfig,
                moduleConfigs
            );
        }
        vm.stopPrank();

        // The address of the original deployment matches the one of this
        // new deployment, even with someone else doing the same deployment.
        // -> success!
        assertEq(address(orchestrator), address(orchestrator_retry_alice));
    }

    function _deployOrchestrator() private returns (address) {
        // Create Empty ModuleConfig
        CP_ICoordinatorFactory.ModuleConfig[] memory moduleConfigs =
            new CP_ICoordinatorFactory.ModuleConfig[](0);

        vm.expectEmit(false, false, false, false);
        emit OrchestratorCreated(0, address(0)); // Since we don't know the id/address of the orchestrator

        // Deploy CP_WorkflowCoordinator
        CP_IWorkflowCoordinator orchestrator = factory.createOrchestrator(
            workflowConfigNoIndependentUpdates,
            fundingManagerConfig,
            authorizerConfig,
            paymentProcessorConfig,
            moduleConfigs
        );

        return address(orchestrator);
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
