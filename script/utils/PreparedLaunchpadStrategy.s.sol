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
    PR_ILaunchpadCoordinatorBuilder
} from "@pr/interfaces/PR_ILaunchpadCoordinatorBuilder.sol";
import {
    PR_IProportionalRewardStakingExternal
} from "@pr/interfaces/PR_IProportionalRewardStakingExternal.sol";
import {
    VM_IMultiAssetVaultRewarder
} from "@vm/interfaces/VM_IMultiAssetVaultRewarder.sol";
import {
    PR_ProportionalRewardStakingExternal
} from "@pr/PR_ProportionalRewardStakingExternal.sol";
import {VM_MultiAssetVaultRewarder} from "@vm/VM_MultiAssetVaultRewarder.sol";
import {
    VM_IQuadraticLaunchpad
} from "@vm/interfaces/VM_IQuadraticLaunchpad.sol";

// Contracts
import {CP_CoordinatorFactory} from "@cp/CP_CoordinatorFactory.sol";
import {CP_ModuleFactory} from "@cp/CP_ModuleFactory.sol";
import {WF_Launchpad} from "@wf/WF_Launchpad.sol";
import {PR_PaymentRouterClient} from "@pr/PR_PaymentRouterClient.sol";
import {
    VM_QuadraticLaunchpadRequiresFactory
} from "@vm/VM_QuadraticLaunchpadRequiresFactory.sol";
import {VM_QuadraticLaunchpad} from "@vm/VM_QuadraticLaunchpad.sol";
import {PR_ExpectingPayment} from "@pr/PR_ExpectingPayment.sol";
import {
    PR_StreamingPaymentProcessor
} from "@pr/PR_StreamingPaymentProcessor.sol";
import {T_Issuance} from "@token/T_Issuance.sol";
import {B_QuadraticFormula} from "@base/B_QuadraticFormula.sol";

// External
import {IERC20} from "@oz/token/ERC20/IERC20.sol";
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

// Helper for receiving ETH in broadcast mode
contract EthReceiver {
    receive() external payable {}
}

/**
 * @title Bonding Curve Workflow Creation Script
 *
 * @notice Script to create and test bonding curve workflows with Launchpad tokens.
 *         This script focuses on:
 *         1. Testing payment deposit functionality
 *         2. Creating bonding curve workflow using Launchpad Factory
 *         3. Testing the complete bonding curve workflow end-to-end
 *         4. Verifying pool creation and initialization
 *
 * @author Mosaic
 */
contract PreparedLaunchpadStrategy is MosaicScript, MetadataCollection {
    // Contract addresses will be loaded dynamically from deployedAddresses.json
    // Fallback to environment variables if file is not available
    ERC20Mock public launchpadToken;

    // Workflow and module addresses
    address public orchestrator;
    CP_IWorkflowCoordinator public bcOrchestrator;
    address public currentStrategyExecutor;
    address public vaultModuleAddress;
    VM_MultiAssetVaultRewarder public vaultModule;

    // Test addresses (using real Anvil accounts)
    address public testUser2Addr = 0x70997970C51812dc3A010C7d01b50e0d17dc79C8; // Account #2

    function prepare() internal {
        _loadDeploymentInfoFromJson();
        _loadWorkflowContracts();

        vaultModuleAddress = L_DependencyReceiver.findModuleByInterface(
            bcOrchestrator, type(VM_IMultiAssetVaultRewarder).interfaceId
        );

        vaultModule = VM_MultiAssetVaultRewarder(payable(vaultModuleAddress));

        currentStrategyExecutor = vaultModule.strategyExecutor();
    }

    /**
     * @notice Load contract addresses from deployedAddresses.json or environment variables
     * @dev Loads orchestrator factory, module factory, governor, orchestrator,
     *      LAUNCHPAD token, and Pool factory addresses with fallback to environment variables
     */
    function _loadWorkflowContracts() internal {
        // Find first orchestrator with Launchpad Factory
        orchestrator = _findLatestOrchestratorWithInterface(
            type(WF_ILaunchpad).interfaceId
        );

        CP_IWorkflowCoordinator orch = CP_IWorkflowCoordinator(orchestrator);
        VM_IVaultManager fundingManager = orch.fundingManager();

        // Get the token from the funding manager using the token() method
        launchpadToken = ERC20Mock(address(fundingManager.token()));

        bcOrchestrator = CP_IWorkflowCoordinator(
            _findLatestOrchestratorWithInterface(
                type(VM_IQuadraticLaunchpad).interfaceId
            )
        );
    }
}
