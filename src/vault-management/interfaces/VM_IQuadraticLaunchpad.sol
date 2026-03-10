// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.0;

import {
    VM_IQuadraticVirtualSupplyRedemption
} from "./VM_IQuadraticVirtualSupplyRedemption.sol";
/**
 * @title   Mosaic Launchpad Bancor Bonding Curve Funding Manager Interface
 *
 * @notice  Interface for the Launchpad Bancor Bonding Curve Funding Manager module
 *          that extends the base bonding curve functionality with Pool
 *          integration for liquidity provision.
 *
 * @dev     This interface defines the contract for managing bonding curves
 *          with Bancor formula and automatic Pool pool creation when
 *          threshold is reached.
 *
 * @custom:security-contact security@mosaic.build
 *                          In case of any concerns or findings, please refer to our Security Policy
 *                          at mosaic.build/security or email us directly!
 *
 * @author  Mosaic
 */

interface VM_IQuadraticLaunchpad is VM_IQuadraticVirtualSupplyRedemption {
    //--------------------------------------------------------------------------
    // Errors

    /// @notice Caller is not authorized to perform this action.
    error FM_BC_Bancor_Launchpad__InvalidSender();

    /// @notice Insufficient collateral token balance for the operation.
    error FM_BC_Bancor_Launchpad__InsufficientCollateralBalance();

    /// @notice Insufficient issuance token balance for the operation.
    error FM_BC_Bancor_Launchpad__InsufficientIssuanceBalance();

    /// @notice Cannot calculate price with zero amount0.
    error FM_BC_Bancor_Launchpad__ZeroAmount0();

    /// @notice Price calculation would result in overflow.
    error FM_BC_Bancor_Launchpad__PriceCalculationOverflow();

    /// @notice Calculated price is too large for safe processing.
    error FM_BC_Bancor_Launchpad__PriceTooLarge();

    /// @notice SqrtPriceX96 calculation would result in overflow.
    error FM_BC_Bancor_Launchpad__SqrtPriceX96Overflow();

    /// @notice Threshold is below the minimum required threshold.
    error FM_BC_Bancor_Launchpad__InvalidThreshold();

    /// @notice Invalid maximum issuance supply provided.
    error FM_BC_Bancor_Launchpad__InvalidMaxIssuanceSupply();

    /// @notice Invalid price provided for calculation.
    error FM_BC_Bancor_Launchpad__InvalidPrice();

    /// @notice Pool creator is not set.
    error FM_BC_Bancor_Launchpad__LM_PoolCreatorNotSet();

    /// @notice Invalid fee vault address provided.
    error FM_BC_Bancor_Launchpad__InvalidFeeVault();

    /// @notice Vault is not set.
    error FM_BC_Bancor_Launchpad__VaultNotSet();

    /// @notice Vault is already set.
    error FM_BC_Bancor_Launchpad__VaultAlreadySet();

    /// @notice Invalid vault allocation basis points (must be 0-10000).
    error FM_BC_Bancor_Launchpad__InvalidVaultAllocation();

    //--------------------------------------------------------------------------
    // Events

    /// @notice Emitted when a pool is created on Pool.
    /// @param  poolAddress The address of the created pool.
    /// @param  collateralAmount The amount of collateral tokens added to the pool.
    /// @param  issuanceAmount The amount of issuance tokens added to the pool.
    /// @param  liquidity The amount of liquidity tokens minted.
    event PoolCreated(
        address indexed poolAddress,
        uint collateralAmount,
        uint issuanceAmount,
        uint liquidity
    );

    /// @notice Emitted when remaining balance is transferred to vault.
    /// @param  vault The vault address.
    /// @param  amount The amount transferred.
    event BalanceTransferredToVault(address indexed vault, uint amount);

    /// @notice Emitted when not enough tokens are available for pool creation.
    /// @param  issuanceAmount The amount of issuance tokens.
    /// @param  collateralAmount The amount of collateral tokens.
    event SkippingPoolCreationDueToNotEnoughTokens(
        uint issuanceAmount, uint collateralAmount
    );

    /// @notice Emitted when project fees are transferred to fee vault.
    /// @param  feeVault The fee vault address.
    /// @param  amount The amount transferred.
    event ProjectFeesTransferredToFeeVault(
        address indexed feeVault, uint amount
    );

    /// @notice Emitted when vault is set.
    /// @param  vault The vault address.
    event VaultSet(address indexed vault);

    //--------------------------------------------------------------------------
    // Public Functions

    /// @notice Returns the address of the issuance token.
    /// @return The address of the issuance token.
    function issuanceTokenAddress() external view returns (address);

    /// @notice Sets the vault address.
    /// @param  vault_ The address of the vault.
    function setVault(address vault_) external;

    /// @notice Returns the address of the vault.
    /// @return The address of the vault.
    function vault() external view returns (address);

    /// @notice Returns the address of the fee vault.
    /// @return The address of the fee vault.
    function feeVault() external view returns (address);
}
