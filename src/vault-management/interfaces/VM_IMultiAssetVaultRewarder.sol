// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.0;

// External Dependencies
import {IERC20} from "@oz/token/ERC20/IERC20.sol";
import {VM_IMultiAssetVault} from "@vm/interfaces/VM_IMultiAssetVault.sol";

/**
 * @title   Mosaic Multi Asset Vault Logic Module Interface
 *
 * @notice  Interface for a vault that supports multiple assets and provides functionality for ERC6909.
 *          This interface allows deposits and withdrawals of various assets, including native ETH.
 *
 * @dev     Defines the interface for {VM_MultiAssetVault} contract.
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
interface VM_IMultiAssetVaultRewarder is VM_IMultiAssetVault {
    //--------------------------------------------------------------------------
    // Errors

    /// @notice Reverts when the caller is not an active module.
    error Module__VM_MultiAssetVaultRewarder__NotActiveModule(address module);
}
