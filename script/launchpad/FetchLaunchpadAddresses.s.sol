// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.24;

import "forge-std/Script.sol";
import "forge-std/console.sol";
import {IERC165} from "forge-std/interfaces/IERC165.sol";

// Scripts
import {MosaicScript} from "script/utils/MosaicScript.s.sol";
import {MetadataCollection} from "script/utils/MetadataCollection.s.sol";
import {L_DependencyReceiver} from "@lib/L_DependencyReceiver.sol";

// Interfaces
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";
import {CP_IModule} from "@cp/interfaces/CP_IModule.sol";
import {
    CP_ICoordinatorFactory
} from "@cp/interfaces/CP_ICoordinatorFactory.sol";
import {VM_IVaultManager} from "@vm/interfaces/VM_IVaultManager.sol";
import {WF_ILaunchpad} from "@wf/interfaces/WF_ILaunchpad.sol";
import {
    PR_IPaymentRouterClient
} from "@pr/interfaces/PR_IPaymentRouterClient.sol";
import {
    VM_IQuadraticVirtualSupplyRedemption
} from "@vm/interfaces/VM_IQuadraticVirtualSupplyRedemption.sol";
import {PR_IExpectingPayment} from "@pr/interfaces/PR_IExpectingPayment.sol";
import {
    VM_IMultiAssetVaultRewarder
} from "@vm/interfaces/VM_IMultiAssetVaultRewarder.sol";
import {
    PR_IProportionalRewardStakingExternal
} from "@pr/interfaces/PR_IProportionalRewardStakingExternal.sol";
import {
    VM_IQuadraticLaunchpad
} from "@vm/interfaces/VM_IQuadraticLaunchpad.sol";

// Contracts
import {CP_CoordinatorFactory} from "@cp/CP_CoordinatorFactory.sol";
import {CP_ModuleFactory} from "@cp/CP_ModuleFactory.sol";
import {PR_PaymentRouterClient} from "@pr/PR_PaymentRouterClient.sol";
import {PR_ExpectingPayment} from "@pr/PR_ExpectingPayment.sol";
import {
    PR_StreamingPaymentProcessor
} from "@pr/PR_StreamingPaymentProcessor.sol";
import {T_Issuance} from "@token/T_Issuance.sol";
import {B_QuadraticFormula} from "@base/B_QuadraticFormula.sol";

// External
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {
    IUniswapV3Factory
} from "@uniswap/v3-core/contracts/interfaces/IUniswapV3Factory.sol";
import {
    IUniswapV3Pool
} from "@uniswap/v3-core/contracts/interfaces/IUniswapV3Pool.sol";
import {
    INonfungiblePositionManager
} from "@etherex/CL/periphery/interfaces/INonfungiblePositionManager.sol";
import {
    PR_IUniswapV3PoolCreator
} from "@pr/interfaces/PR_IUniswapV3PoolCreator.sol";

// Mocks
import {ERC20Mock} from "test/utils/mocks/ERC20Mock.sol";

contract FetchLaunchpadAddresses is MosaicScript, MetadataCollection {
    // address public orchestratorFactory;
    // address public orchestrator;

    function run() external {
        _loadDeploymentInfoFromJson();

        uint chainId = block.chainid;

        console.log("Chain ID", chainId);

        console.log(
            "Singleton - CP_ProtocolAdmin: ",
            proxyDeployments["CP_ProtocolAdmin"]
        );
        console.log(
            "Singleton - CP_ModuleFactory: ",
            proxyDeployments["CP_ModuleFactory"]
        );
        console.log(
            "Singleton - CP_CoordinatorFactory: ",
            proxyDeployments["CP_CoordinatorFactory"]
        );

        // Find first orchestrator with Launchpad Factory
        address orchestratorAddress = _findLatestOrchestratorWithInterface(
            type(WF_ILaunchpad).interfaceId
        );
        console.log(
            "The Launchpad Factory - IOrchestrator: ", orchestratorAddress
        );

        address launchpadFactory = L_DependencyReceiver.findModuleByInterface(
            CP_IWorkflowCoordinator(orchestratorAddress),
            type(WF_ILaunchpad).interfaceId
        );
        console.log("The Launchpad Factory - WF_ILaunchpad: ", launchpadFactory);

        console.log(
            "The Launchpad Factory - Funding Manager: ",
            address(
                CP_IWorkflowCoordinator(orchestratorAddress).fundingManager()
            )
        );

        console.log(
            "The Launchpad Factory - The Collateral Token: ",
            address(
                CP_IWorkflowCoordinator(orchestratorAddress).fundingManager()
                    .token()
            )
        );

        address lastBcWorkflow = _findLatestOrchestratorWithInterface(
            type(VM_IQuadraticLaunchpad).interfaceId
        );

        console.log("A Launchpad Workflow - IOrchestrator: ", lastBcWorkflow);

        console.log(
            "A Launchpad Workflow - Funding Manager: ",
            address(CP_IWorkflowCoordinator(lastBcWorkflow).fundingManager())
        );

        console.log(
            "A Launchpad Workflow - VM_MultiAssetVaultRewarder: ",
            L_DependencyReceiver.findModuleByInterface(
                CP_IWorkflowCoordinator(lastBcWorkflow),
                type(VM_IMultiAssetVaultRewarder).interfaceId
            )
        );

        console.log(
            "A Launchpad Workflow - PR_ProportionalRewardStakingExternal: ",
            L_DependencyReceiver.findModuleByInterface(
                CP_IWorkflowCoordinator(lastBcWorkflow),
                type(PR_IProportionalRewardStakingExternal).interfaceId
            )
        );
    }
}
