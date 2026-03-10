// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.24;

import "forge-std/Script.sol";
import "forge-std/console.sol";
import {IERC165} from "forge-std/interfaces/IERC165.sol";

// Scripts
import {MosaicScript} from "script/utils/MosaicScript.s.sol";
import {MetadataCollection} from "script/utils/MetadataCollection.s.sol";
import {
    RequireFactoryCodeAssistant
} from "script/utils/RequireFactoryCodeAssistant.s.sol";
import {L_DependencyReceiver} from "@lib/L_DependencyReceiver.sol";

// Interfaces
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";
import {CP_IModule} from "@cp/interfaces/CP_IModule.sol";
import {
    CP_ICoordinatorFactory
} from "@cp/interfaces/CP_ICoordinatorFactory.sol";
import {
    WF_ILaunchpadRequiresStaking
} from "@wf/interfaces/WF_ILaunchpadRequiresStaking.sol";
import {
    PR_IPaymentRouterClient
} from "@pr/interfaces/PR_IPaymentRouterClient.sol";
import {
    VM_IQuadraticVirtualSupplyRedemption
} from "@vm/interfaces/VM_IQuadraticVirtualSupplyRedemption.sol";
import {PR_IExpectingPayment} from "@pr/interfaces/PR_IExpectingPayment.sol";
import {CP_IBeacon} from "@cp/interfaces/CP_IBeacon.sol";
import {
    CP_IDeterministicDeployer
} from "@cp/interfaces/CP_IDeterministicDeployer.sol";
import {
    PR_ILaunchpadCoordinatorBuilder
} from "@pr/interfaces/PR_ILaunchpadCoordinatorBuilder.sol";

// Contracts
import {CP_CoordinatorFactory} from "@cp/CP_CoordinatorFactory.sol";
import {CP_ModuleFactory} from "@cp/CP_ModuleFactory.sol";
import {CP_ProtocolAdmin} from "@cp/CP_ProtocolAdmin.sol";
import {WF_LaunchpadRequiresStaking} from "@wf/WF_LaunchpadRequiresStaking.sol";
import {PR_PaymentRouterClient} from "@pr/PR_PaymentRouterClient.sol";
import {PR_ExpectingPayment} from "@pr/PR_ExpectingPayment.sol";
import {
    PR_StreamingPaymentProcessor
} from "@pr/PR_StreamingPaymentProcessor.sol";
import {T_Issuance} from "@token/T_Issuance.sol";
import {CP_DeterministicDeployer} from "@cp/CP_DeterministicDeployer.sol";

// External
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

// Mocks
import {ERC20Mock} from "test/utils/mocks/ERC20Mock.sol";

/**
 * @title Workflow Deployment Script
 *
 * @notice Script to deploy a complete workflow with Launchpad Factory and PaymentRouter modules.
 *         This script demonstrates the full workflow creation process including:
 *         1. Creating a workflow with LaunchpadFactory and PaymentRouter modules
 *         2. Setting up ExpectingPayment callbacks and module communication
 *         3. Deploying and registering VM_QuadraticLaunchpadRequiresFactory module
 *         4. Testing the complete workflow configuration
 *
 * @author Mosaic
 */
contract LaunchpadFactoryRequireStakingDeploy is
    MosaicScript,
    MetadataCollection,
    RequireFactoryCodeAssistant
{
    address private launchpadToken = 0x0000000000000000000000000000000000000000;
    address private feeVault = 0x7a0cCa02E9Bc34205C72bB15B277d7559669F175;

    address private poolFactoryAddress = helperConfig.getUniswapV3PoolFactory();
    address private positionManagerAddress =
        helperConfig.getUniswapV3PositionManager();

    address private orchestrator;

    function run() external {
        require(deployer != address(0), "Deployer address is not set");
        _loadDeploymentInfoFromJson();
        _deployMockLaunchpadToken();
        _createWorkflowWithLaunchpadFactory();
        _setupExpectingPayment();
        _supplyDependencies(orchestrator);
        _updateLaunchpadFactoryAddress();
        _deployBancorLaunchpadModule();
    }

    function _deployMockLaunchpadToken() internal {
        // Deploy mock Launchpad token first
        if (launchpadToken == address(0)) {
            vm.startBroadcast(deployer);
            {
                launchpadToken =
                    address(new ERC20Mock("Launchpad Token", "LAUNCHPAD"));
                console.log("Mock Launchpad token deployed at", launchpadToken);
            }
            vm.stopBroadcast();
        }
    }

    function _createWorkflowWithLaunchpadFactory() internal {
        uint minAmount = 1000e18;

        CP_ICoordinatorFactory.ModuleConfig memory launchpadFactoryConfig =
            CP_ICoordinatorFactory.ModuleConfig({
                metadata: metadata_WF_LaunchpadRequiresStaking,
                configData: abi.encode(
                    minAmount, proxyDeployments["CP_CoordinatorFactory"]
                )
            });

        CP_ICoordinatorFactory.ModuleConfig memory paymentRouterConfig =
            CP_ICoordinatorFactory.ModuleConfig({
                metadata: metadata_PR_PaymentRouterClient,
                configData: abi.encode()
            });

        CP_ICoordinatorFactory.ModuleConfig memory bcOrchestratorBuilderConfig =
            CP_ICoordinatorFactory.ModuleConfig({
                metadata: metadata_PR_LaunchpadCoordinatorBuilder,
                configData: abi.encode(
                    PR_ILaunchpadCoordinatorBuilder.ConfigData({
                        positionManager: positionManagerAddress,
                        collateralToken: launchpadToken,
                        feeVault: feeVault,
                        launchpadBcMetadata: metadata_VM_QuadraticLaunchpadRequiresFactory
                    })
                )
            });

        // Create array of optional modules
        CP_ICoordinatorFactory.ModuleConfig[] memory optionalModules =
            new CP_ICoordinatorFactory.ModuleConfig[](3);
        optionalModules[0] = launchpadFactoryConfig;
        optionalModules[1] = paymentRouterConfig;
        optionalModules[2] = bcOrchestratorBuilderConfig;

        _createWorkflowWithOptionalModules(optionalModules);
    }

    function _createWorkflowWithOptionalModules(CP_ICoordinatorFactory
                .ModuleConfig[] memory optionalModules) internal {
        vm.startBroadcast();

        // Create workflow configuration
        CP_ICoordinatorFactory.WorkflowConfig memory workflowConfig =
            CP_ICoordinatorFactory.WorkflowConfig({
                independentUpdates: false, independentUpdateAdmin: address(0)
            });

        // Create authorizer configuration (required module)
        CP_ICoordinatorFactory.ModuleConfig memory authorizerConfig =
            CP_ICoordinatorFactory.ModuleConfig({
                metadata: metadata_AG_Roles,
                configData: abi.encode(deployer) // Initial admin
            });

        // Create funding manager configuration (required module)
        CP_ICoordinatorFactory.ModuleConfig memory fundingManagerConfig =
            CP_ICoordinatorFactory.ModuleConfig({
                metadata: metadata_PR_ExpectingPayment,
                configData: abi.encode(
                    launchpadToken,
                    1 days, // startSpan
                    365 days, // cliff
                    366 days // endSpan
                )
            });

        // Create payment processor configuration (required module) - Use PR_StreamingPaymentProcessor
        CP_ICoordinatorFactory.ModuleConfig memory paymentProcessorConfig =
            CP_ICoordinatorFactory.ModuleConfig({
                metadata: metadata_PR_StreamingPaymentProcessor,
                configData: abi.encode(0, 0, 0) // startSpan, cliff, endSpan for streaming
            });

        // Create the workflow
        CP_IWorkflowCoordinator newOrchestrator = CP_CoordinatorFactory(
                proxyDeployments["CP_CoordinatorFactory"]
            )
            .createOrchestrator(
                workflowConfig,
                fundingManagerConfig,
                authorizerConfig,
                paymentProcessorConfig,
                optionalModules
            );

        orchestrator = address(newOrchestrator);

        vm.stopBroadcast();

        console.log("Workflow created successfully!", orchestrator);
    }

    function _setupExpectingPayment() internal {
        vm.startBroadcast(deployer);

        CP_IWorkflowCoordinator orch = CP_IWorkflowCoordinator(orchestrator);
        PR_ExpectingPayment expectingPayment =
            PR_ExpectingPayment(address(orch.fundingManager()));

        address launchpadFactoryModule =
            L_DependencyReceiver.findModuleByInterface(
                orch, type(WF_ILaunchpadRequiresStaking).interfaceId
            );

        address paymentRouterModule = L_DependencyReceiver.findModuleByInterface(
            orch, type(PR_IPaymentRouterClient).interfaceId
        );

        expectingPayment.setExpectingPaymentCallback(launchpadFactoryModule);
        expectingPayment.setPaymentRouter(paymentRouterModule);

        // Grant PAYMENT_PUSHER_ROLE to the funding manager so it can call pushPayment
        PR_PaymentRouterClient(paymentRouterModule)
            .grantModuleRole(
                PR_PaymentRouterClient(paymentRouterModule)
                    .PAYMENT_PUSHER_ROLE(),
                address(orch.fundingManager())
            );

        vm.stopBroadcast();
        console.log("Expecting payment setup successfully!");
    }

    /**
     * @notice Updates the FACTORY_ADDRESS address in VM_QuadraticLaunchpadRequiresFactory.sol
     * @dev This function finds the FACTORY_ADDRESS line and replaces the entire declaration with the new factory address
     */
    function _updateLaunchpadFactoryAddress() internal {
        // Get the Launchpad Factory address from the orchestrator
        CP_IWorkflowCoordinator orch = CP_IWorkflowCoordinator(orchestrator);
        address launchpadFactoryAddress =
            L_DependencyReceiver.findModuleByInterface(
                orch, type(WF_ILaunchpadRequiresStaking).interfaceId
            );

        require(
            launchpadFactoryAddress != address(0),
            "Launchpad Factory not found in orchestrator"
        );

        // Update the code with new factory address
        updateLaunchpadFactoryAddressInCode(launchpadFactoryAddress);

        console.log(
            "FACTORY_ADDRESS updated successfully with address:",
            vm.toString(launchpadFactoryAddress)
        );
    }

    /**
     * @notice Deploys the VM_QuadraticLaunchpadRequiresFactory module implementation
     * @dev This function deploys the module implementation (similar to what was removed from SingletonDeployer_v1)
     */
    function _deployBancorLaunchpadModule() internal {
        // Compile the updated contract file
        bytes memory bytecode = compileLaunchpadContract();

        _deployImplementationWithCustomCode(
            metadata_VM_QuadraticLaunchpadRequiresFactory.title, bytecode
        );

        _deployBeacon(
            metadata_VM_QuadraticLaunchpadRequiresFactory,
            implementationDeployments[metadata_VM_QuadraticLaunchpadRequiresFactory.title]
        );

        _registerLateBeacon(metadata_VM_QuadraticLaunchpadRequiresFactory);
        console.log("Bancor launchpad module deployed successfully!");
    }
}
