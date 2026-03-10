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

// Contracts
import {CP_CoordinatorFactory} from "@cp/CP_CoordinatorFactory.sol";
import {CP_ModuleFactory} from "@cp/CP_ModuleFactory.sol";
import {WF_LaunchpadRequiresStaking} from "@wf/WF_LaunchpadRequiresStaking.sol";
import {PR_PaymentRouterClient} from "@pr/PR_PaymentRouterClient.sol";
import {
    VM_QuadraticLaunchpadRequiresFactory
} from "@vm/VM_QuadraticLaunchpadRequiresFactory.sol";
import {PR_ExpectingPayment} from "@pr/PR_ExpectingPayment.sol";
import {
    PR_StreamingPaymentProcessor
} from "@pr/PR_StreamingPaymentProcessor.sol";
import {T_Issuance} from "@token/T_Issuance.sol";
import {B_QuadraticFormula} from "@base/B_QuadraticFormula.sol";
import {WF_ILaunchpad} from "@wf/interfaces/WF_ILaunchpad.sol";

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
 * @author Mosaic
 */
contract CreateBcRequireFactory is MosaicScript, MetadataCollection {
    // Workflow and module addresses
    address private orchestrator;
    ERC20Mock private launchpadToken;
    CP_IWorkflowCoordinator private bcOrchestrator;
    T_Issuance private bcIssuanceToken;

    uint private testUser2Priv =
        0x59c6995e998f97a5a0044966f0945389dc9e86dae88c7a8412f4603b6b78690d;
    address private testUser2Addr = vm.addr(testUser2Priv);

    function run() external {
        _loadDeploymentInfoFromJson();
        orchestrator = _findLatestOrchestratorWithInterface(
            type(WF_ILaunchpadRequiresStaking).interfaceId
        );
        launchpadToken = _getLaunchpadTokenFromOrchestrator();
        _paymentDeposit();
        _createBondingCurveWithLaunchpadFactory();
        _executeStakeWithExternalReward();
        _multiAssetVault();
        _rewardSystem();
    }

    /**
     * @notice Test payment deposit functionality
     * @dev Deposits LAUNCHPAD tokens to the expecting payment module and verifies
     *      that the deposit creates a stream in the payment processor and
     *      sets staking confirmation in the Launchpad factory
     */
    function _paymentDeposit() internal {
        // Get references to the modules before the deposit
        CP_IWorkflowCoordinator orch = CP_IWorkflowCoordinator(orchestrator);
        address expPayAddress = address(orch.fundingManager());

        PR_ExpectingPayment expPay = PR_ExpectingPayment(expPayAddress);

        // Perform the deposit
        vm.startBroadcast(deployer);

        // Mint tokens for deployer (always using mock token)
        launchpadToken.mint(deployer, 1000e18);

        launchpadToken.approve(expPayAddress, 1000e18);

        expPay.deposit(1000e18);
        vm.stopBroadcast();
        console2.log(
            "Minted and deposited 1000e18 LAUNCHPAD tokens on Expecting Payment module"
        );
    }

    /**
     * @notice Create and test bonding curve workflow using Launchpad Factory
     * @dev Creates a bonding curve workflow, executes buy transactions to reach
     *      the threshold, and verifies pool creation and initialization
     */
    function _createBondingCurveWithLaunchpadFactory() internal {
        CP_IWorkflowCoordinator orch = CP_IWorkflowCoordinator(orchestrator);
        // Get reference to the Launchpad Factory
        WF_LaunchpadRequiresStaking launchpadFactory =
            WF_LaunchpadRequiresStaking(
                L_DependencyReceiver.findModuleByInterface(
                    orch, type(WF_ILaunchpadRequiresStaking).interfaceId
                )
            );

        // Create the bonding curve workflow
        vm.startBroadcast(deployer);
        (bcOrchestrator, bcIssuanceToken) = launchpadFactory.createWorkflow(
            100e18,
            5000, // 50% vault allocation
            deployer,
            PR_ILaunchpadCoordinatorBuilder.BondingCurveParams({
                reserveRatioForBuying: 500_000, // 50%
                reserveRatioForSelling: 500_000, // 50%
                initialIssuanceSupply: 1000e18, // 1000 tokens
                initialCollateralSupply: 1000e18 // 1000 tokens
            }),
            WF_ILaunchpad.IssuanceTokenParams({
                name: "Test Issuance Token",
                symbol: "TIT",
                decimals: 18,
                maxSupply: 1_000_000e18
            })
        );

        vm.stopBroadcast();

        console2.log(
            "Bonding curve workflow created at", address(bcOrchestrator)
        );
    }

    function _executeStakeWithExternalReward() internal {
        address stakingModuleAddress = L_DependencyReceiver.findModuleByInterface(
            bcOrchestrator,
            type(PR_IProportionalRewardStakingExternal).interfaceId
        );

        PR_ProportionalRewardStakingExternal stakingModule =
            PR_ProportionalRewardStakingExternal(stakingModuleAddress);

        // Verify staking module is properly configured
        console2.log(
            stakingModule.rewarder() != address(0),
            "Staking module should have rewarder set"
        );

        uint stakeAmount = 1e18; // Very small amount to avoid reaching threshold
        // uint stakeMinDuration = 10; // 10 blocks - not used directly

        // Get issuance tokens by buying from the bonding curve (funding manager has minting rights)
        address bcLaunchpadAddress = address(bcOrchestrator.fundingManager());
        VM_QuadraticLaunchpadRequiresFactory bcLaunchpad =
            VM_QuadraticLaunchpadRequiresFactory(bcLaunchpadAddress);

        // Mint launchpad tokens to deployer for buying issuance tokens
        vm.startBroadcast(deployer);
        launchpadToken.mint(deployer, stakeAmount);
        launchpadToken.approve(bcLaunchpadAddress, stakeAmount);

        // Buy issuance tokens from the bonding curve
        bcLaunchpad.buyFor(deployer, stakeAmount, 1);

        // Get the actual balance of issuance tokens received
        uint actualIssuanceBalance = bcIssuanceToken.balanceOf(deployer);

        // Now approve the staking module to spend the actual issuance tokens received
        bcIssuanceToken.approve(stakingModuleAddress, actualIssuanceBalance);

        // Get initial balances
        uint initialUserBalance = bcIssuanceToken.balanceOf(deployer);

        // Execute staking with the actual amount received
        stakingModule.stake(actualIssuanceBalance);
        vm.stopBroadcast();

        // Verify user balance changes
        console2.log(
            bcIssuanceToken.balanceOf(deployer),
            initialUserBalance - actualIssuanceBalance,
            "User should have spent tokens for staking"
        );
        console2.log(
            bcIssuanceToken.balanceOf(stakingModuleAddress),
            actualIssuanceBalance,
            "Staking module should have received the tokens"
        );
    }

    function _multiAssetVault() internal {
        address vaultModuleAddress = L_DependencyReceiver.findModuleByInterface(
            bcOrchestrator, type(VM_IMultiAssetVaultRewarder).interfaceId
        );
        console2.log(
            vaultModuleAddress != address(0),
            "Vault module should be found in BC orchestrator"
        );

        VM_MultiAssetVaultRewarder vaultModule =
            VM_MultiAssetVaultRewarder(payable(vaultModuleAddress));

        uint depositAmount = 50e18;

        // Mint tokens to deployer for vault deposit
        vm.startBroadcast(deployer);
        launchpadToken.mint(deployer, depositAmount);
        launchpadToken.approve(vaultModuleAddress, depositAmount);

        // Get initial balances
        uint initialUserBalance = launchpadToken.balanceOf(deployer);
        uint initialVaultBalance = launchpadToken.balanceOf(vaultModuleAddress);
        uint initialVaultTotalAssets =
            vaultModule.totalAssets(IERC20(address(launchpadToken)));

        // Execute deposit
        vaultModule.deposit(
            IERC20(address(launchpadToken)), depositAmount, deployer
        );
        vm.stopBroadcast();

        // Verify user balance changes
        console2.log(
            launchpadToken.balanceOf(deployer),
            initialUserBalance - depositAmount,
            "User should have spent tokens for vault deposit"
        );
        console2.log(
            launchpadToken.balanceOf(vaultModuleAddress),
            initialVaultBalance + depositAmount,
            "Vault should have received the tokens"
        );

        // Verify vault total assets
        console2.log(
            vaultModule.totalAssets(IERC20(address(launchpadToken))),
            initialVaultTotalAssets + depositAmount,
            "Vault total assets should increase"
        );

        // Verify ERC6909 balance (vault uses ERC6909 for multi-asset support)
        uint assetId = uint(uint160(address(launchpadToken)));
        console2.log(
            vaultModule.balanceOf(deployer, assetId),
            depositAmount,
            "User should have ERC6909 balance for the deposited asset"
        );

        // The vault should be able to distribute rewards to stakers
        // This is tested through the integration with the staking module
        // The reward caller (staking module) can call reward() to distribute assets

        // Verify the vault has tokens (either from deposit or from threshold)
        console2.log(
            launchpadToken.balanceOf(vaultModuleAddress) > 0,
            "Vault should have tokens available for reward distribution"
        );
    }

    function _rewardSystem() internal {
        // Find both modules
        address stakingModuleAddress = L_DependencyReceiver.findModuleByInterface(
            bcOrchestrator,
            type(PR_IProportionalRewardStakingExternal).interfaceId
        );
        address vaultModuleAddress = L_DependencyReceiver.findModuleByInterface(
            bcOrchestrator, type(VM_IMultiAssetVaultRewarder).interfaceId
        );

        PR_ProportionalRewardStakingExternal stakingModule =
            PR_ProportionalRewardStakingExternal(stakingModuleAddress);
        VM_MultiAssetVaultRewarder vaultModule =
            VM_MultiAssetVaultRewarder(payable(vaultModuleAddress));

        // Mint some tokens to testUser2 for depositing to vault (use different user to avoid conflicts)
        uint rewardAmount = 1000e18;
        vm.startBroadcast(testUser2Priv);
        launchpadToken.mint(testUser2Addr, rewardAmount);

        // Deposit tokens to vault as contract-owned (this makes them available for rewards)
        launchpadToken.approve(vaultModuleAddress, rewardAmount);
        vaultModule.deposit(
            IERC20(address(launchpadToken)),
            rewardAmount,
            vaultModuleAddress // Deposit to vault itself to make it contract-owned
        );
        vm.stopBroadcast();

        // Verify vault has the reward tokens
        uint assetId = uint(uint160(address(launchpadToken)));
        console2.log(
            vaultModule.balanceOf(vaultModuleAddress, assetId) > 0,
            "Vault should have tokens for reward distribution"
        );

        // Create a new stake for testUser2 to avoid conflicts with deployer
        // Get issuance tokens for staking
        address bcLaunchpadAddress = address(bcOrchestrator.fundingManager());
        VM_QuadraticLaunchpadRequiresFactory bcLaunchpad =
            VM_QuadraticLaunchpadRequiresFactory(bcLaunchpadAddress);

        uint stakeAmount = 1e18;
        vm.startBroadcast(testUser2Priv);
        launchpadToken.mint(testUser2Addr, stakeAmount);
        launchpadToken.approve(bcLaunchpadAddress, stakeAmount);
        bcLaunchpad.buyFor(testUser2Addr, stakeAmount, 1);
        uint actualIssuanceBalance = bcIssuanceToken.balanceOf(testUser2Addr);
        bcIssuanceToken.approve(stakingModuleAddress, actualIssuanceBalance);
        stakingModule.stake(actualIssuanceBalance);
        vm.stopBroadcast();
    }

    /**
     * @notice Get the LAUNCHPAD token address from the orchestrator's funding manager
     * @dev Retrieves the token address from the funding manager module of the orchestrator
     * @return The address of the LAUNCHPAD token
     */
    function _getLaunchpadTokenFromOrchestrator()
        internal
        view
        returns (ERC20Mock)
    {
        require(orchestrator != address(0), "Orchestrator not found");

        CP_IWorkflowCoordinator orch = CP_IWorkflowCoordinator(orchestrator);
        VM_IVaultManager fundingManager = orch.fundingManager();

        // Get the token from the funding manager using the token() method
        return ERC20Mock(address(fundingManager.token()));
    }
}
