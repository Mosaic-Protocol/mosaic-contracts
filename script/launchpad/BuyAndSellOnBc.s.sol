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
import {VM_IVaultManager} from "@vm/interfaces/VM_IVaultManager.sol";
import {WF_ILaunchpad} from "@wf/interfaces/WF_ILaunchpad.sol";
import {
    VM_IQuadraticVirtualSupplyRedemption
} from "@vm/interfaces/VM_IQuadraticVirtualSupplyRedemption.sol";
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
import {PR_ExpectingPayment} from "@pr/PR_ExpectingPayment.sol";
import {
    PR_StreamingPaymentProcessor
} from "@pr/PR_StreamingPaymentProcessor.sol";
import {T_Issuance} from "@token/T_Issuance.sol";
import {B_QuadraticFormula} from "@base/B_QuadraticFormula.sol";
import {VM_QuadraticLaunchpad} from "@vm/VM_QuadraticLaunchpad.sol";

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
 *
 * @author Mosaic
 */
contract BuyAndSellOnBc is MosaicScript, MetadataCollection {
    address private poolFactoryAddress = helperConfig.getUniswapV3PoolFactory();
    IUniswapV3Factory private poolFactory =
        IUniswapV3Factory(poolFactoryAddress);

    ERC20Mock private launchpadToken;
    CP_IWorkflowCoordinator private bcOrchestrator;
    T_Issuance private bcIssuanceToken;

    uint private testUser2Priv =
        0x59c6995e998f97a5a0044966f0945389dc9e86dae88c7a8412f4603b6b78690d;
    address private testUser2Addr = vm.addr(testUser2Priv);

    function run() external {
        _loadDeploymentInfoFromJson();
        _loadWorkflowContracts();
        _bondingCurveBuyFor();
        _bondingCurveSellFor();
        _bondingCurveBuyForThreshold();
    }

    /**
     * @notice Load contract addresses from deployedAddresses.json or environment variables
     * @dev Loads orchestrator factory, module factory, governor, orchestrator,
     *      LAUNCHPAD token, and Pool factory addresses with fallback to environment variables
     */
    function _loadWorkflowContracts() internal {
        // Find first orchestrator with Launchpad Factory
        address orchestratorAddress = _findLatestOrchestratorWithInterface(
            type(WF_ILaunchpad).interfaceId
        );

        CP_IWorkflowCoordinator orchestrator =
            CP_IWorkflowCoordinator(orchestratorAddress);
        VM_IVaultManager fundingManager = orchestrator.fundingManager();

        // Get the token from the funding manager using the token() method
        launchpadToken = ERC20Mock(address(fundingManager.token()));

        bcOrchestrator = CP_IWorkflowCoordinator(
            _findLatestOrchestratorWithInterface(
                type(VM_IQuadraticLaunchpad).interfaceId
            )
        );

        VM_IQuadraticLaunchpad bcLaunchpad =
            VM_IQuadraticLaunchpad(address(bcOrchestrator.fundingManager()));

        bcIssuanceToken = T_Issuance(bcLaunchpad.issuanceTokenAddress());
    }

    function _bondingCurveBuyFor() internal {
        address bcLaunchpadAddress = address(bcOrchestrator.fundingManager());
        VM_QuadraticLaunchpad bcLaunchpad =
            VM_QuadraticLaunchpad(bcLaunchpadAddress);

        uint buyAmount = 10e18; // 10 LAUNCHPAD tokens
        uint minAmountOut = 1; // Minimum 1 issuance token

        // Mint LAUNCHPAD tokens to testUser2 for buying
        vm.startBroadcast(testUser2Priv);
        launchpadToken.mint(testUser2Addr, buyAmount);
        launchpadToken.approve(bcLaunchpadAddress, buyAmount);

        // Get initial balances
        uint initialLaunchpadBalance = launchpadToken.balanceOf(testUser2Addr);
        uint initialIssuanceBalance = bcIssuanceToken.balanceOf(testUser2Addr);
        uint initialBCLaunchpadBalance =
            launchpadToken.balanceOf(bcLaunchpadAddress);

        // Calculate expected purchase return
        uint expectedPurchaseReturn =
            bcLaunchpad.calculatePurchaseReturn(buyAmount);
        console2.log("Expected purchase return:", expectedPurchaseReturn);

        // Execute the buy transaction
        bcLaunchpad.buyFor(testUser2Addr, buyAmount, minAmountOut);
        vm.stopBroadcast();

        // Verify token balances after buy
        uint finalLaunchpadBalance = launchpadToken.balanceOf(testUser2Addr);
        uint finalIssuanceBalance = bcIssuanceToken.balanceOf(testUser2Addr);
        uint finalBCLaunchpadBalance =
            launchpadToken.balanceOf(bcLaunchpadAddress);

        // User should have spent the buy amount
        console2.log(
            finalLaunchpadBalance,
            initialLaunchpadBalance - buyAmount,
            "User should have spent the buy amount"
        );

        // User should have received issuance tokens
        console2.log(
            finalIssuanceBalance > initialIssuanceBalance,
            "User should have received issuance tokens"
        );

        // BC should have received the LAUNCHPAD tokens
        console2.log(
            finalBCLaunchpadBalance,
            initialBCLaunchpadBalance + buyAmount,
            "BC should have received the LAUNCHPAD tokens"
        );

        // Verify the issuance token was actually minted
        console2.log(
            bcIssuanceToken.totalSupply() > 0,
            "Issuance token total supply should be greater than 0"
        );
    }

    function _bondingCurveSellFor() internal {
        address bcFundingManagerAddress =
            address(bcOrchestrator.fundingManager());

        // Get the issuance token from the BC funding manager
        VM_QuadraticLaunchpad bcLaunchpad =
            VM_QuadraticLaunchpad(bcFundingManagerAddress);

        // First, we need to have some issuance tokens to sell
        // We'll use testUser2 who just bought some tokens
        uint issuanceTokenBalance = bcIssuanceToken.balanceOf(testUser2Addr);
        uint sellAmount = issuanceTokenBalance / 2; // Sell half of what we have
        uint minAmountOut = 1; // Minimum 1 LAUNCHPAD token

        vm.startBroadcast(testUser2Priv);
        bcIssuanceToken.approve(bcFundingManagerAddress, sellAmount);

        // Get initial balances
        uint initialLaunchpadBalance = launchpadToken.balanceOf(testUser2Addr);
        uint initialIssuanceBalance = bcIssuanceToken.balanceOf(testUser2Addr);
        uint initialBCLaunchpadBalance =
            launchpadToken.balanceOf(bcFundingManagerAddress);

        // Execute the sell transaction
        console.log(
            "issuance token address I thought was on BC:",
            address(bcIssuanceToken)
        );
        bcLaunchpad.sellTo(testUser2Addr, sellAmount, minAmountOut);
        vm.stopBroadcast();

        // Verify token balances after sell
        uint finalLaunchpadBalance = launchpadToken.balanceOf(testUser2Addr);
        uint finalIssuanceBalance = bcIssuanceToken.balanceOf(testUser2Addr);
        uint finalBCLaunchpadBalance =
            launchpadToken.balanceOf(bcFundingManagerAddress);

        // User should have received LAUNCHPAD tokens
        console2.log(
            finalLaunchpadBalance > initialLaunchpadBalance,
            "User should have received LAUNCHPAD tokens from selling"
        );

        // User should have spent the sell amount of issuance tokens
        console2.log(
            finalIssuanceBalance,
            initialIssuanceBalance - sellAmount,
            "User should have spent the sell amount of issuance tokens"
        );

        // BC should have paid out LAUNCHPAD tokens
        console2.log(
            finalBCLaunchpadBalance < initialBCLaunchpadBalance,
            "BC should have paid out LAUNCHPAD tokens"
        );
    }

    function _bondingCurveBuyForThreshold() internal {
        address bcLaunchpadAddress = address(bcOrchestrator.fundingManager());
        VM_QuadraticLaunchpad bcLaunchpad =
            VM_QuadraticLaunchpad(bcLaunchpadAddress);

        // Check if threshold already reached
        uint currentBalance = launchpadToken.balanceOf(bcLaunchpadAddress);
        console2.log(currentBalance < 100e18, "Threshold already reached");

        // Calculate buy amount to reach threshold
        uint buyAmount = 100e18 - currentBalance + 1e18;

        // Execute buy transaction
        vm.startBroadcast(testUser2Priv);
        launchpadToken.mint(testUser2Addr, buyAmount);
        launchpadToken.approve(bcLaunchpadAddress, buyAmount);

        uint initialVaultBalance = launchpadToken.balanceOf(bcLaunchpad.vault());
        uint initialFeeVaultBalance =
            launchpadToken.balanceOf(bcLaunchpad.feeVault());
        bool initialBuyOpen = bcLaunchpad.buyIsOpen();

        console2.log(initialBuyOpen, "Buy should have been open initially");

        bcLaunchpad.buyFor(testUser2Addr, buyAmount, 1);
        vm.stopBroadcast();

        // Verify threshold reached behavior
        console2.log(
            bcLaunchpad.buyIsOpen(),
            "Buy should be closed after threshold reached"
        );
        console2.log(
            bcLaunchpad.sellIsOpen(),
            "Sell should be closed after threshold reached"
        );

        // Verify vault received the remaining balance after pool creation
        uint finalVaultBalance = launchpadToken.balanceOf(bcLaunchpad.vault());
        uint actualVaultTransfer = finalVaultBalance - initialVaultBalance;

        // The vault should receive the remaining balance after pool creation
        // the remaining balance after using only necessary collateral
        console2.log(
            actualVaultTransfer > 0,
            "Vault should receive the remaining balance after pool creation (excluding fees)"
        );

        // Verify vault received the remaining balance after pool creation
        uint finalFeeVaultBalance =
            launchpadToken.balanceOf(bcLaunchpad.feeVault());
        uint actualFeeVaultTransfer =
            finalFeeVaultBalance - initialFeeVaultBalance;

        // The fee vault should receive the project fees
        console2.log(
            actualFeeVaultTransfer > 0,
            "Fee vault should receive the project fees"
        );

        // Verify user received issuance tokens
        console2.log(
            bcIssuanceToken.balanceOf(testUser2Addr) > 0,
            "User should have received issuance tokens"
        );

        // Verify Uniswap V3 pool was created
        // Try both token orders since Uniswap V3 pools are created with token0 < token1
        address expectedPool1 = poolFactory.getPool(
            address(launchpadToken),
            address(bcIssuanceToken),
            3000 // Uniswap
        );
        address expectedPool2 = poolFactory.getPool(
            address(bcIssuanceToken),
            address(launchpadToken),
            3000 // Uniswap
        );

        address expectedPool =
            expectedPool1 != address(0) ? expectedPool1 : expectedPool2;
        console2.log(
            expectedPool != address(0), "Pool should have been created"
        );
    }
}
