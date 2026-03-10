// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.0;

import "forge-std/Test.sol";
import "forge-std/console.sol";

// Internal Dependencies:
import {E2EModuleRegistry} from "test/e2e/E2EModuleRegistry.sol";
import {
    B_IDependencyReceiver
} from "@base/interfaces/B_IDependencyReceiver.sol";
import {L_DependencyReceiver} from "@lib/L_DependencyReceiver.sol";

import {CP_ProtocolAdmin} from "@cp/CP_ProtocolAdmin.sol";
import {CP_FeeRegistry} from "@cp/CP_FeeRegistry.sol";

import {CP_TransactionReverter} from "@cp/CP_TransactionReverter.sol";
import {CP_TransactionRelay} from "@cp/CP_TransactionRelay.sol";

import {CP_Beacon, CP_IBeacon} from "@cp/CP_Beacon.sol";

import {CP_BeaconProxy} from "@cp/CP_BeaconProxy.sol";

// Factories
import {
    CP_ModuleFactory,
    CP_IModuleFactory,
    CP_IModule
} from "@cp/CP_ModuleFactory.sol";
import {
    CP_CoordinatorFactory,
    CP_ICoordinatorFactory
} from "@cp/CP_CoordinatorFactory.sol";

// CP_WorkflowCoordinator
import {
    CP_WorkflowCoordinator,
    CP_IWorkflowCoordinator
} from "@cp/CP_WorkflowCoordinator.sol";

import {
    VM_IQuadraticVirtualSupplyRedemption
} from "@vm/interfaces/VM_IQuadraticVirtualSupplyRedemption.sol";
import {B_QuadraticFormula} from "@base/B_QuadraticFormula.sol";

// Mocks
import {ERC20Mock} from "test/utils/mocks/ERC20Mock.sol";

// External Dependencies
import {
    TransparentUpgradeableProxy
} from "@oz/proxy/transparent/TransparentUpgradeableProxy.sol";
import {IERC165} from "@oz/utils/introspection/IERC165.sol";

/**
 * @dev Base contract for e2e tests.
 */
contract E2ETest is E2EModuleRegistry {
    // Factory instances.
    CP_CoordinatorFactory orchestratorFactory;

    // CP_WorkflowCoordinator implementation.
    CP_WorkflowCoordinator orchestratorImpl;

    // Beacon of the CP_WorkflowCoordinator implementation
    CP_Beacon orchestratorBeacon;

    // Mock token for funding.
    ERC20Mock token;

    // Reverter
    CP_TransactionReverter reverter;

    // Forwarder
    CP_TransactionRelay forwarder;

    CP_FeeRegistry feeManager;

    function setUp() public virtual {
        // Basic Setup function. This function es overridden and expanded by child E2E tests

        // Deploy a reverter used to enable proper pausing
        reverter = new CP_TransactionReverter();

        // Deploy a forwarder used to enable metatransactions
        forwarder = new CP_TransactionRelay();

        // Deploy the Fee Manager
        feeManager = CP_FeeRegistry(
            address(
                new TransparentUpgradeableProxy( // based on openzeppelins TransparentUpgradeableProxy
                    address(new CP_FeeRegistry()), // Implementation Address
                    communityMultisig, // Admin
                    bytes("") // data field that could have been used for calls, but not necessary
                )
            )
        );

        feeManager.init(address(this), treasury, 0, 0);

        // Deploy Governance Contract

        gov = CP_ProtocolAdmin(
            address(
                new TransparentUpgradeableProxy( // based on openzeppelins TransparentUpgradeableProxy
                    address(new CP_ProtocolAdmin()), // Implementation Address
                    communityMultisig, // Admin
                    bytes("") // data field that could have been used for calls, but not necessary
                )
            )
        );

        // Deploy CP_ModuleFactory implementation.
        CP_ModuleFactory moduleFactoryImpl =
            new CP_ModuleFactory(address(reverter), address(forwarder));

        CP_Beacon moduleFactoryBeacon = new CP_Beacon(
            address(reverter), address(gov), 1, address(moduleFactoryImpl), 0, 0
        );

        moduleFactory = CP_ModuleFactory(
            address(new CP_BeaconProxy(CP_Beacon(moduleFactoryBeacon)))
        );

        // Initialize the Governor first, as this
        // needs to store the moduleFactory in order for the
        // callback mechanism to work.
        gov.init(
            communityMultisig,
            teamMultisig,
            1 weeks,
            address(feeManager),
            address(moduleFactory)
        );

        // Now we can initialize the module factory,
        // as the governor knows about it.
        moduleFactory.init(
            address(gov), new CP_IModule.Metadata[](0), new CP_IBeacon[](0)
        );

        // Deploy a Mock funding token for testing.

        // Set gov as the default beacon owner
        DEFAULT_BEACON_OWNER = address(gov);

        token = new ERC20Mock("Mock", "MOCK");

        // Deploy CP_WorkflowCoordinator implementation.
        orchestratorImpl = new CP_WorkflowCoordinator(address(forwarder));

        orchestratorBeacon = new CP_Beacon(
            address(reverter), address(gov), 1, address(orchestratorImpl), 0, 0
        );

        // Deploy CP_CoordinatorFactory implementation.
        CP_CoordinatorFactory orchestatorFactoryImpl =
            new CP_CoordinatorFactory(address(forwarder));

        CP_Beacon orchestatorFactoryBeacon = new CP_Beacon(
            address(reverter),
            address(gov),
            1,
            address(orchestatorFactoryImpl),
            0,
            0
        ); // @note This needs to be updated to contain the correct versions / Think of concept for the orchestatorFactory Version

        orchestratorFactory = CP_CoordinatorFactory(
            address(new CP_BeaconProxy(CP_Beacon(orchestatorFactoryBeacon)))
        );

        orchestratorFactory.init(
            moduleFactory.governor(), orchestratorBeacon, address(moduleFactory)
        );
    }

    // Creates an orchestrator with the supplied config and the stored module config.
    // Can be overridden, shouldn't need to
    // NOTE: It's important to send the module configurations in order, since it will copy from the array.
    // The order should be:
    //      moduleConfigurations[0]  => FundingManager
    //      moduleConfigurations[1]  => Authorizer
    //      moduleConfigurations[2]  => PaymentProcessor
    //      moduleConfigurations[3:] => Additional Logic Modules
    function _create_E2E_Orchestrator(
        CP_ICoordinatorFactory.WorkflowConfig memory _config,
        CP_ICoordinatorFactory.ModuleConfig[] memory _moduleConfigurations
    ) internal virtual returns (CP_IWorkflowCoordinator) {
        // Prepare array of optional modules (hopefully can be made more succinct in the future)
        uint amtOfOptionalModules = _moduleConfigurations.length - 3;

        CP_ICoordinatorFactory.ModuleConfig[] memory optionalModules =
            new CP_ICoordinatorFactory.ModuleConfig[](amtOfOptionalModules);

        for (uint i = 0; i < amtOfOptionalModules; i++) {
            optionalModules[i] = _moduleConfigurations[i + 3];
        }

        // Create orchestrator
        return orchestratorFactory.createOrchestrator(
            _config,
            _moduleConfigurations[0],
            _moduleConfigurations[1],
            _moduleConfigurations[2],
            optionalModules
        );
    }

    function _supplyDependencies(address orchestrator_, address prankster_)
        internal
    {
        CP_IWorkflowCoordinator orchestrator =
            CP_IWorkflowCoordinator(orchestrator_);
        address[] memory modules = orchestrator.listModules();
        for (uint i = 0; i < modules.length; i++) {
            if (IERC165(modules[i])
                    .supportsInterface(type(B_IDependencyReceiver).interfaceId))
            {
                B_IDependencyReceiver dependencyReceiver =
                    B_IDependencyReceiver(modules[i]);
                address[] memory dependencies =
                    L_DependencyReceiver.findAllDependencies(
                        dependencyReceiver, orchestrator
                    );
                vm.startPrank(prankster_);
                {
                    dependencyReceiver.supplyDependencies(dependencies);
                }
                vm.stopPrank();
            }
        }
    }
}
