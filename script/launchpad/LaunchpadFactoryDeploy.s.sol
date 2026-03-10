// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.24;

import "forge-std/Script.sol";
import "forge-std/console.sol";
import {IERC165} from "forge-std/interfaces/IERC165.sol";

// Scripts
import {MosaicScript} from "script/utils/MosaicScript.s.sol";
import {MetadataCollection} from "script/utils/MetadataCollection.s.sol";

// Interfaces
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";
import {CP_IModule} from "@cp/interfaces/CP_IModule.sol";
import {
    CP_ICoordinatorFactory
} from "@cp/interfaces/CP_ICoordinatorFactory.sol";
import {WF_ILaunchpad} from "@wf/interfaces/WF_ILaunchpad.sol";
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
import {WF_Launchpad} from "@wf/WF_Launchpad.sol";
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
 *         3. Deploying and registering VM_QuadraticLaunchpad module
 *         4. Testing the complete workflow configuration
 *
 * @author Mosaic
 */
contract LaunchpadFactoryDeploy is MosaicScript, MetadataCollection {
    address private launchpadToken = 0x0000000000000000000000000000000000000000;
    address private feeVault = 0x7a0cCa02E9Bc34205C72bB15B277d7559669F175;

    address private positionManagerAddress =
        helperConfig.getUniswapV3PositionManager();

    address private orchestrator;

    function run() external {
        require(deployer != address(0), "Deployer address is not set");
        _loadDeploymentInfoFromJson();
        _deployMockLaunchpadToken();
        _createWorkflowWithLaunchpadFactory();
        _supplyDependencies(orchestrator);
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
        CP_ICoordinatorFactory.ModuleConfig memory launchpadFactoryConfig =
            CP_ICoordinatorFactory.ModuleConfig({
                metadata: metadata_WF_Launchpad,
                configData: abi.encode(
                    proxyDeployments["CP_CoordinatorFactory"]
                )
            });

        CP_ICoordinatorFactory.ModuleConfig memory bcOrchestratorBuilderConfig =
            CP_ICoordinatorFactory.ModuleConfig({
                metadata: metadata_PR_LaunchpadCoordinatorBuilder,
                configData: abi.encode(
                    PR_ILaunchpadCoordinatorBuilder.ConfigData({
                        positionManager: positionManagerAddress,
                        collateralToken: launchpadToken,
                        feeVault: feeVault,
                        launchpadBcMetadata: metadata_VM_QuadraticLaunchpad
                    })
                )
            });

        // Create array of optional modules
        CP_ICoordinatorFactory.ModuleConfig[] memory optionalModules =
            new CP_ICoordinatorFactory.ModuleConfig[](2);
        optionalModules[0] = launchpadFactoryConfig;
        optionalModules[1] = bcOrchestratorBuilderConfig;

        createWorkflowWithOptionalModules(optionalModules);
    }

    function createWorkflowWithOptionalModules(CP_ICoordinatorFactory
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
                metadata: metadata_VM_DepositVault,
                configData: abi.encode(launchpadToken)
            });

        // Create payment processor configuration (required module) - Use PR_StreamingPaymentProcessor
        CP_ICoordinatorFactory.ModuleConfig memory paymentProcessorConfig =
            CP_ICoordinatorFactory.ModuleConfig({
                metadata: metadata_PR_SimplePaymentProcessor,
                configData: abi.encode()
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
}
