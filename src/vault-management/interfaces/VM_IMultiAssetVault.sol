// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.0;

// External Dependencies
import {IERC20} from "@oz/token/ERC20/IERC20.sol";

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
interface VM_IMultiAssetVault {
    //--------------------------------------------------------------------------
    // Events

    /// @notice Emitted when assets are deposited into the vault.
    /// @param   caller The address of the caller initiating the deposit.
    /// @param   owner The address of the owner of the deposited assets.
    /// @param   asset The address of the asset being deposited.
    /// @param   assetAmount The amount of the asset being deposited.
    event Module__VM_MultiAssetVault__Deposit(
        address indexed caller,
        address indexed owner,
        IERC20 indexed asset,
        uint assetAmount
    );

    //--------------------------------------------------------------------------
    // Errors

    /// @notice Reverts when the amount of ETH sent with the transaction does not match the expected amount.
    error Module__VM_MultiAssetVault__IncorrectAmount();

    /// @notice Reverts when an invalid strategy executor address is provided.
    error Module__VM_MultiAssetVault__InvalidStrategyExecutor();

    /// @notice Reverts when array lengths do not match in strategy execution.
    error Module__VM_MultiAssetVault__ArrayLengthsMismatch();

    /// @notice Reverts when a strategy call fails.
    error Module__VM_MultiAssetVault__CallFailed();

    //--------------------------------------------------------------------------
    // Functions

    /// @notice Returns the address of the strategy executor.
    /// @return strategyExecutor_ The address of the strategy executor.
    function strategyExecutor()
        external
        view
        returns (address strategyExecutor_);

    /// @notice Executes arbitrary strategies by calling multiple contracts.
    /// @dev    Only callable by the authorized strategy executor. Executes calls in sequence.
    /// @param   contracts_ Array of contract addresses to call.
    /// @param   data_ Array of call data for each contract.
    /// @param   msgValues_ Array of ETH values to send with each call.
    function executeStrategy(
        address[] calldata contracts_,
        bytes[] calldata data_,
        uint[] calldata msgValues_
    ) external;
}
