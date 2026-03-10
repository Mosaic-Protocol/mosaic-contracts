// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// Internal Dependencies
import {CP_Module} from "@cp/CP_Module.sol";
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";
import {
    VM_IMultiAssetVaultRewarder
} from "@vm/interfaces/VM_IMultiAssetVaultRewarder.sol";

/**
 * @title   VM_MultiAssetVault Mock
 *
 * @notice  Mock version of VM_MultiAssetVault for testing purposes.
 *
 * @author  Mosaic
 */
contract VM_MultiAssetVaultRewarder_Mock is
    CP_Module,
    VM_IMultiAssetVaultRewarder
{
    address public rewardCaller;
    address public strategyExecutor;

    /// @inheritdoc CP_Module
    function supportsInterface(bytes4 interfaceId)
        public
        view
        virtual
        override(CP_Module)
        returns (bool)
    {
        return interfaceId == type(VM_IMultiAssetVaultRewarder).interfaceId
            || super.supportsInterface(interfaceId);
    }

    /// @inheritdoc CP_Module
    function init(
        CP_IWorkflowCoordinator orchestrator_,
        Metadata memory metadata,
        bytes memory /*configData_*/
    ) external virtual override(CP_Module) initializer {
        __Module_init(orchestrator_, metadata);
    }

    function setRewardCaller(address _rewardCaller) external {
        rewardCaller = _rewardCaller;
    }

    // Mock implementations for testing
    function deposit(address asset, uint amount, address receiver) external {
        // Mock implementation
    }

    function withdraw(address asset, uint amount, address receiver) external {
        // Mock implementation
    }

    function balanceOf(address account, uint id) external view returns (uint) {
        return 0; // Mock implementation
    }

    function executeStrategy(
        address[] calldata contracts,
        bytes[] calldata data,
        uint[] calldata msgValues
    ) external {
        // Mock implementation
    }

    function setStrategyExecutor(address _strategyExecutor) external {
        strategyExecutor = _strategyExecutor;
    }
}
