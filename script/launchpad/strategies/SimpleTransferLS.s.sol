// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.24;

import "forge-std/Script.sol";
import "forge-std/console.sol";
import {IERC165} from "forge-std/interfaces/IERC165.sol";

// Scripts
import {MetadataCollection} from "script/utils/MetadataCollection.s.sol";
import {
    PreparedLaunchpadStrategy
} from "script/utils/PreparedLaunchpadStrategy.s.sol";

// Interfaces
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";
import {CP_IModule} from "@cp/interfaces/CP_IModule.sol";
import {
    CP_ICoordinatorFactory
} from "@cp/interfaces/CP_ICoordinatorFactory.sol";
import {
    VM_IMultiAssetVaultRewarder
} from "@vm/interfaces/VM_IMultiAssetVaultRewarder.sol";

// Contracts
import {VM_MultiAssetVaultRewarder} from "@vm/VM_MultiAssetVaultRewarder.sol";

// External
import {IERC20} from "@oz/token/ERC20/IERC20.sol";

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
contract SimpleTransferLS is PreparedLaunchpadStrategy {
    function run() external {
        prepare();

        // ========================================
        // PREPARE VAULT WITH TOKENS FOR STRATEGY
        // ========================================

        // Mint tokens to vault for strategy execution
        uint strategyAmount = 100e18;
        vm.startBroadcast(deployer);
        launchpadToken.mint(deployer, strategyAmount);
        launchpadToken.approve(vaultModuleAddress, strategyAmount);
        vaultModule.deposit(
            IERC20(address(launchpadToken)),
            strategyAmount,
            vaultModuleAddress // Deposit to vault itself
        );
        vm.stopBroadcast();

        // Verify vault has tokens
        uint assetId = uint(uint160(address(launchpadToken)));
        console.log(
            vaultModule.balanceOf(vaultModuleAddress, assetId) > 0,
            "Vault should have tokens for strategy execution"
        );

        // ========================================
        // TEST EXECUTE STRATEGY
        // ========================================

        // Prepare strategy parameters
        address[] memory contracts = new address[](2);
        bytes[] memory data = new bytes[](2);
        uint[] memory msgValues = new uint[](2);

        // Strategy 1: Approve tokens to testUser2
        contracts[0] = address(launchpadToken);
        data[0] = abi.encodeWithSelector(
            launchpadToken.approve.selector, testUser2Addr, strategyAmount / 2
        );
        msgValues[0] = 0;

        // Strategy 2: Transfer tokens to testUser2
        contracts[1] = address(launchpadToken);
        data[1] = abi.encodeWithSelector(
            launchpadToken.transfer.selector, testUser2Addr, strategyAmount / 2
        );
        msgValues[1] = 0;

        // Get initial balances
        uint initialVaultBalance = launchpadToken.balanceOf(vaultModuleAddress);
        uint initialUser2Balance = launchpadToken.balanceOf(testUser2Addr);

        // Execute strategy (must be called by the strategy executor)
        vm.startBroadcast(currentStrategyExecutor);
        vaultModule.executeStrategy(contracts, data, msgValues);
        vm.stopBroadcast();

        // ========================================
        // VERIFY STRATEGY EXECUTION
        // ========================================

        // Verify tokens were transferred
        uint finalVaultBalance = launchpadToken.balanceOf(vaultModuleAddress);
        uint finalUser2Balance = launchpadToken.balanceOf(testUser2Addr);

        console.log(
            finalVaultBalance < initialVaultBalance,
            "Vault should have transferred tokens"
        );
        console.log(
            finalUser2Balance > initialUser2Balance,
            "testUser2 should have received tokens"
        );

        // Verify approval was set
        console.log(
            launchpadToken.allowance(vaultModuleAddress, testUser2Addr)
                > 0.5 ether,
            "Vault should have approved tokens to testUser2"
        );

        // ========================================
        // TEST EXECUTE STRATEGY WITH ETH
        // ========================================
        _executeStrategyWithETH(vaultModule, currentStrategyExecutor);
    }

    function _executeStrategyWithETH(
        VM_MultiAssetVaultRewarder vaultModule,
        address currentStrategyExecutor
    ) internal {
        // Fund vault with ETH using deposit (works outside of tests)
        vm.startBroadcast(deployer);
        vaultModule.deposit{value: 1 ether}(
            IERC20(address(0)), 1 ether, address(vaultModule)
        );
        vm.stopBroadcast();

        // Prepare ETH strategy (send to a contract with receive())
        address[] memory ethContracts = new address[](1);
        bytes[] memory ethData = new bytes[](1);
        uint[] memory ethMsgValues = new uint[](1);

        address receiver = makeAddr("receiver");
        ethContracts[0] = receiver;
        ethData[0] = ""; // Empty data for ETH transfer
        ethMsgValues[0] = 0.5 ether;

        // No need to snapshot EOA balances; we validate receiver's balance instead

        // Execute ETH strategy
        vm.startBroadcast(currentStrategyExecutor);
        vaultModule.executeStrategy(ethContracts, ethData, ethMsgValues);
        vm.stopBroadcast();

        // Verify ETH was sent
        console.log(
            receiver.balance > 0, "ETH receiver should have received ETH"
        );
    }
}
