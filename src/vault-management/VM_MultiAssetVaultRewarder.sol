// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// Internal Dependencies
import {VM_MultiAssetVault} from "@vm/VM_MultiAssetVault.sol";

// Internal Interfaces
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";
import {
    VM_IMultiAssetVaultRewarder
} from "@vm/interfaces/VM_IMultiAssetVaultRewarder.sol";

import {PR_IRewarder} from "@pr/interfaces/PR_IRewarder.sol";

// External Dependencies
import {IERC20} from "@oz/token/ERC20/IERC20.sol";
import {SafeERC20} from "@oz/token/ERC20/utils/SafeERC20.sol";
import {Address} from "@oz/utils/Address.sol";

/**
 * @title   Mosaic Multi Asset Vault Logic Module
 *
 * @notice  A vault that supports multiple assets and provides functionality for ERC6909.
 *          This contract allows deposits and withdrawals of various assets, including native ETH.
 *
 * @dev     Implements {VM_IMultiAssetVault} and {PR_IRewarder} interfaces.
 *          Native ETH is represented by address(0).
 *
 * @custom:security-contact security@mosaic.build
 *                          In case of any concerns or findings, please refer
 *                          to our Security Policy at mosaic.build/security
 *                          or email us directly!
 *
 * @custom:version 1.1.0
 *
 * @author  Mosaic
 */
contract VM_MultiAssetVaultRewarder is
    VM_MultiAssetVault,
    VM_IMultiAssetVaultRewarder,
    PR_IRewarder
{
    using SafeERC20 for IERC20;

    //--------------------------------------------------------------------------
    // Initializer

    /// @inheritdoc VM_MultiAssetVault
    function init(
        CP_IWorkflowCoordinator orchestrator_,
        Metadata memory metadata,
        bytes memory configData_
    ) external virtual override(VM_MultiAssetVault) initializer {
        __VM_MultiAssetVault_Init(
            orchestrator_, metadata, abi.decode(configData_, (address))
        );
    }

    //--------------------------------------------------------------------------
    // Introspection

    /// @inheritdoc VM_MultiAssetVault
    function supportsInterface(bytes4 interfaceId)
        public
        view
        virtual
        override(VM_MultiAssetVault)
        returns (bool supportsInterface_)
    {
        return interfaceId == type(VM_IMultiAssetVaultRewarder).interfaceId
            || interfaceId == type(PR_IRewarder).interfaceId
            || VM_MultiAssetVault.supportsInterface(interfaceId);
    }

    //--------------------------------------------------------------------------
    // Modifiers

    /// @dev	Verifies that the caller is an active module.
    /// @param  module The address of the module
    modifier onlyModule(address module) {
        _onlyModule(module);
        _;
    }

    //--------------------------------------------------------------------------
    // Public Functions - Mutating Functions

    /// @notice Distributes part of the contract balance as rewards to a receiver based on the multiplier and divisor.
    /// @dev    Only callable by the authorized reward caller. Distributes rewards proportionally
    ///         based on the multiplier and divisor.
    /// @param   receiver_ The address of the receiver to receive rewards.
    /// @param   multiplier_ The multiplier to apply to the balance of each asset.
    /// @param   divisor_ The divisor to apply to the balance of each asset.
    function reward(address receiver_, uint multiplier_, uint divisor_)
        external
        onlyModule(_msgSender())
    {
        // Early exit if no tokens to distribute
        if (contractOwnedTokensIndex == 0) {
            return;
        }

        // Early exit if no staking activity
        if (divisor_ == 0) {
            return;
        }

        for (uint i = 0; i < contractOwnedTokensIndex; i++) {
            _rewardAsset(
                _getContractOwnedToken(i), receiver_, multiplier_, divisor_
            );
        }
    }

    //--------------------------------------------------------------------------
    // Internal Functions

    //--------------------------------------------------------------------------
    // Reward Distribution

    /// @notice Distributes rewards for a specific asset to a receiver.
    /// @param   asset_ The address of the asset to distribute as reward.
    /// @param   receiver_ The address of the receiver receiving the reward.
    /// @param   multiplier_ The multiplier to apply to the balance of the asset.
    /// @param   divisor_ The divisor to apply to the balance of the asset.
    function _rewardAsset(
        address asset_,
        address receiver_,
        uint multiplier_,
        uint divisor_
    ) internal {
        uint balance = balanceOf[address(this)][uint(uint160(asset_))];

        // Skip if no balance
        if (balance == 0) {
            return;
        }

        // Calculate reward amount
        uint rewardAmount = multiplier_ * balance / divisor_;

        // Skip if no reward to distribute
        if (rewardAmount == 0) {
            return;
        }

        // Burn the tokens from the contract
        _burn(address(this), uint(uint160(asset_)), rewardAmount);

        // Transfer the actual ERC20 tokens
        if (asset_ == address(0)) {
            Address.sendValue(payable(receiver_), rewardAmount);
        } else {
            IERC20(asset_).safeTransfer(receiver_, rewardAmount);
        }
    }

    /// @dev	Verifies that the caller is an active module.
    /// @param  module The address of the module.
    function _onlyModule(address module) internal view {
        if (!orchestrator().isModule(module)) {
            revert Module__VM_MultiAssetVaultRewarder__NotActiveModule(module);
        }
    }
}
