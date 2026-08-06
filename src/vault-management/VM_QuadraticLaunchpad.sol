// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// Internal Interfaces
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";
import {CP_IModule} from "@cp/interfaces/CP_IModule.sol";
import {B_IQuadraticFormula} from "@base/interfaces/B_IQuadraticFormula.sol";
import {VM_IQuadraticLaunchpad} from "./interfaces/VM_IQuadraticLaunchpad.sol";
import {PR_IPoolCreator} from "@pr/interfaces/PR_IPoolCreator.sol";

// Internal Dependencies
import {
    VM_QuadraticVirtualSupplyRedemption
} from "./VM_QuadraticVirtualSupplyRedemption.sol";
import {B_DependencyReceiver} from "@base/B_DependencyReceiver.sol";

// External Interfaces
import {IERC20} from "@oz/token/ERC20/IERC20.sol";
import {IERC20Metadata} from "@oz/token/ERC20/extensions/IERC20Metadata.sol";

// External Dependencies
import {
    ERC165Upgradeable
} from "@oz-up/utils/introspection/ERC165Upgradeable.sol";

// External Libraries
import {Math} from "@oz/utils/math/Math.sol";

// External Libraries
import {SafeERC20} from "@oz/token/ERC20/utils/SafeERC20.sol";

/**
 * @title   Mosaic Launchpad Bancor Bonding Curve Funding Manager
 *
 * @notice  Funding manager that implements a Bancor bonding curve with automatic
 *          pool creation when threshold is reached. Extends the base
 *          bonding curve functionality with liquidity provision capabilities.
 *
 * @dev     Extends {VM_QuadraticVirtualSupplyRedemption} and integrates with
 *          Pool for automatic liquidity provision. When the threshold is
 *          reached, a configurable portion of the balance is transferred to a vault
 *          and the remaining portion is used to create a Pool with issuance tokens.
 *
 * @custom:security-contact security@mosaic.build
 *                          In case of any concerns or findings, please refer to our Security Policy
 *                          at mosaic.build/security or email us directly!
 *
 * @author  Mosaic
 */
contract VM_QuadraticLaunchpad is
    VM_IQuadraticLaunchpad,
    VM_QuadraticVirtualSupplyRedemption,
    B_DependencyReceiver
{
    using SafeERC20 for IERC20;

    //--------------------------------------------------------------------------
    // Storage

    /// @dev    Constant for Q96.
    uint internal constant Q96 = 0x1000000000000000000000000;

    /// @dev    Token that is accepted by this funding manager for deposits
    IERC20 private _token;

    /// @dev    Max issuance supply for pool creation.
    uint private _maxIssuanceSupply;

    /// @dev    Threshold for redeeming and triggering pool creation.
    uint public threshold;

    /// @dev    Vault address for redeeming funds.
    address public vault;

    /// @dev    Fee vault address for project fees.
    address public feeVault;

    /// @dev    Pool creator for creating pools.
    PR_IPoolCreator public poolCreator;

    /// @dev    Vault allocation in basis points (e.g., 5000 = 50%).
    uint private _vaultAllocationBps;

    /// @dev    Storage gap for future upgrades.
    uint[50] private __gap;

    //--------------------------------------------------------------------------
    // Initializer

    /// @notice Initializes the Launchpad Bancor Bonding Curve Funding Manager.
    /// @dev    Only callable during the initialization.
    /// @param  orchestrator_ The orchestrator contract.
    /// @param  metadata The metadata of the module.
    /// @param  configData The configuration data of the module.
    function init(
        CP_IWorkflowCoordinator orchestrator_,
        CP_IModule.Metadata memory metadata,
        bytes memory configData
    ) external virtual override initializer {
        __VM_QuadraticLaunchpad_Init(orchestrator_, metadata, configData);
    }

    /// @notice Internal initializer for the Launchpad Bancor Bonding Curve Funding Manager.
    /// @dev    Only callable during the initialization.
    /// @param  orchestrator_ The orchestrator contract.
    /// @param  metadata The metadata of the module.
    /// @param  configData The configuration data of the module.
    function __VM_QuadraticLaunchpad_Init(
        CP_IWorkflowCoordinator orchestrator_,
        CP_IModule.Metadata memory metadata,
        bytes memory configData
    ) internal {
        __Module_init(orchestrator_, metadata);

        (
            address issuanceToken,
            address acceptedToken,
            address _feeVault,
            uint threshold_,
            uint maxIssuanceSupply,
            uint vaultAllocationBps_,
            BondingCurveProperties memory bondingCurveProperties,
            address vault_
        ) = abi.decode(
            configData,
            (
                address,
                address,
                address,
                uint,
                uint,
                uint,
                BondingCurveProperties,
                address
            )
        );

        vault = vault_; // this can be address(0) and be set later on _supplyDependencies

        if (threshold_ < 2000) {
            // 1000 tokens is the minimum required for the pool
            // We only use 50% of the balance for the pool, so 2000 is the minimum required
            revert FM_BC_Bancor_Launchpad__InvalidThreshold();
        }

        // Validate vault allocation (must be between 0 and 10000 basis points)
        if (vaultAllocationBps_ > 10_000) {
            revert FM_BC_Bancor_Launchpad__InvalidVaultAllocation();
        }

        // Validate max issuance supply to prevent overflow
        if (maxIssuanceSupply == 0 || maxIssuanceSupply > type(uint128).max) {
            revert VM_IQuadraticLaunchpad.FM_BC_Bancor_Launchpad__InvalidMaxIssuanceSupply();
        }
        threshold = threshold_;
        feeVault = _feeVault;
        _maxIssuanceSupply = maxIssuanceSupply;
        _vaultAllocationBps = vaultAllocationBps_;

        // Ensure we have valid addresses
        if (feeVault == address(0)) {
            revert FM_BC_Bancor_Launchpad__InvalidFeeVault();
        }

        // #region COPY FROM VM_QuadraticVirtualSupplyRedemption
        // Set accepted token
        _token = IERC20(acceptedToken);

        // Cache token decimals for collateral
        collateralTokenDecimals = IERC20Metadata(address(_token)).decimals();

        // Set issuance token. This also caches the decimals
        _setIssuanceToken(issuanceToken);

        // Check for valid Bancor Formula
        if (!ERC165Upgradeable(bondingCurveProperties.formula)
                .supportsInterface(type(B_IQuadraticFormula).interfaceId)) {
            revert Module__VM_QuadraticVirtualSupplyRedemption__InvalidB_QuadraticFormula();
        }
        // Set formula contract
        formula = B_IQuadraticFormula(bondingCurveProperties.formula);
        // Set virtual issuance token supply
        _setVirtualIssuanceSupply(bondingCurveProperties.initialIssuanceSupply);
        // Set virtual collateral supply
        _setVirtualCollateralSupply(
            bondingCurveProperties.initialCollateralSupply
        );
        // Set reserve ratio for buying
        _setReserveRatioForBuying(bondingCurveProperties.reserveRatioForBuying);
        // Set reserve ratio for selling
        _setReserveRatioForSelling(
            bondingCurveProperties.reserveRatioForSelling
        );
        // Set buy fee percentage
        _setBuyFee(bondingCurveProperties.buyFee);
        // Set sell fee percentage
        _setSellFee(bondingCurveProperties.sellFee);
        // Set buying functionality to open if true. By default buying is false
        buyIsOpen = bondingCurveProperties.buyIsOpen;
        // Set selling functionality to open if true. By default selling is false
        sellIsOpen = bondingCurveProperties.sellIsOpen;

        emit OrchestratorTokenSet(acceptedToken, collateralTokenDecimals);
        // #endregion
    }

    //--------------------------------------------------------------------------
    // Introspection

    /// @inheritdoc VM_QuadraticVirtualSupplyRedemption
    function supportsInterface(bytes4 interfaceId)
        public
        view
        virtual
        override(VM_QuadraticVirtualSupplyRedemption)
        returns (bool supportsInterface_)
    {
        return interfaceId == type(VM_IQuadraticLaunchpad).interfaceId
            || interfaceId == type(B_DependencyReceiver).interfaceId
            || super.supportsInterface(interfaceId);
    }

    /// @inheritdoc B_DependencyReceiver
    function _getDependencyInterfaceIds(uint8 extraSize_)
        internal
        view
        virtual
        override
        returns (bytes4[] memory interfaceIds, uint8 writeIndex)
    {
        (interfaceIds, writeIndex) =
            super._getDependencyInterfaceIds(extraSize_ + 2);
        interfaceIds[writeIndex] = type(PR_IPoolCreator).interfaceId;
        writeIndex++;
    }

    /// @inheritdoc B_DependencyReceiver
    function _supplyDependencies(address[] memory dependencies_)
        internal
        virtual
        override
        returns (uint8 readIndex)
    {
        readIndex = super._supplyDependencies(dependencies_);
        poolCreator = PR_IPoolCreator(dependencies_[readIndex]);
    }

    //--------------------------------------------------------------------------
    // Public Mutating Functions

    /// @inheritdoc VM_QuadraticVirtualSupplyRedemption
    function buyFor(address _receiver, uint _depositAmount, uint _minAmountOut)
        public
        virtual
        override(VM_QuadraticVirtualSupplyRedemption)
    {
        if (vault == address(0)) {
            revert FM_BC_Bancor_Launchpad__VaultNotSet();
        }

        super.buyFor(_receiver, _depositAmount, _minAmountOut);

        uint totalBalance = token().balanceOf(address(this));

        if (totalBalance >= threshold) {
            _thresholdReached();
        }
    }

    /// @notice Sets the vault address.
    /// @dev    Sets the vault address. Restricted to orchestrator admin to prevent
    ///         front-running attacks where a mempool observer sets the vault to an
    ///         attacker-controlled address before the legitimate call lands.
    /// @param  vault_ The address of the vault.
    function setVault(address vault_) external onlyOrchestratorAdmin {
        if (vault != address(0)) {
            revert FM_BC_Bancor_Launchpad__VaultAlreadySet();
        }
        vault = vault_;
    }

    //--------------------------------------------------------------------------
    // Public View Functions

    /// @inheritdoc VM_QuadraticVirtualSupplyRedemption
    function token()
        public
        view
        virtual
        override(VM_QuadraticVirtualSupplyRedemption)
        returns (IERC20 token_)
    {
        return _token;
    }

    /// Added a function to return the progress toward the bonding curve threshold
    function thresholdProgress() public view returns (uint) {
        return token().balanceOf(address(this));
    }

    /// @notice Returns the address of the issuance token.
    /// @dev    Returns the address of the issuance token.
    /// @return issuanceTokenAddress_ The address of the issuance token.
    function issuanceTokenAddress()
        public
        view
        virtual
        returns (address issuanceTokenAddress_)
    {
        issuanceTokenAddress_ = address(issuanceToken);
    }

    //--------------------------------------------------------------------------
    // Internal Functions

    /// @notice Handles the threshold reached event.
    /// @dev    This function is called when the threshold is reached.
    ///         It creates a pool on Pool with the provided collateral and issuance token amounts.
    ///         It also closes the buying and selling functionalities.
    ///         It transfers the remaining balance to the _vault provided at init.
    ///
    ///         CEI pattern applied: state flags are set before any external calls
    ///         to prevent reentrancy into buyFor() during pool creation.
    function _thresholdReached() internal {
        // CEI: close buying/selling BEFORE any external call (poolCreator.createPool)
        buyIsOpen = false;
        sellIsOpen = false;

        (uint collateralAmount, uint issuanceAmount) =
            _calcAmountsForPoolCreation();

        if (issuanceAmount < 1000 || collateralAmount < 1000) {
            emit SkippingPoolCreationDueToNotEnoughTokens(
                issuanceAmount, collateralAmount
            );
            return; // Its impossible to create a pool with less than 1000 tokens of each
        }

        uint issuanceBalance = issuanceToken.balanceOf(address(this));

        if (issuanceAmount > issuanceBalance) {
            // Mint tokens directly to this contract for the pool creation
            _handleIssuanceTokensAfterBuy(
                address(this), issuanceAmount - issuanceBalance
            );
        }

        uint160 sqrtPriceX96 =
            _calculateSqrtPriceX96(this.getStaticPriceForBuying() / (1e6 * 1e6));

        _createPool(collateralAmount, issuanceAmount, sqrtPriceX96);

        // Transfer project fees to fee vault
        uint projectFees = projectCollateralFeeCollected;
        if (projectFees > 0) {
            projectCollateralFeeCollected = 0;
            token().safeTransfer(feeVault, projectFees);
            emit ProjectFeesTransferredToFeeVault(feeVault, projectFees);
        }

        // Transfer the remaining balance (excluding project fees) to the vault
        uint remainingBalance = token().balanceOf(address(this));
        if (remainingBalance > 0) {
            token().safeTransfer(vault, remainingBalance);
            emit BalanceTransferredToVault(vault, remainingBalance);
        }
    }

    function _calcAmountsForPoolCreation()
        internal
        view
        returns (uint collateralAmount, uint issuanceAmount)
    {
        // getStaticPriceForBuying() returns a value in PPM² format
        // (PPM * PPM * collateral / (issuance * reserveRatio)).
        // Normalize to a standard 1e18 unit for correct ratio calculation
        // to avoid integer division precision loss.
        uint currentPrice = this.getStaticPriceForBuying() / (1e6 * 1e6);
        uint availableIssuanceTokenAmount = _maxIssuanceSupply
            + issuanceToken.balanceOf(address(this))
            - issuanceToken.totalSupply();
        // Exclude project fees from available collateral for pool creation
        uint availableCollateralTokenAmount =
            token().balanceOf(address(this)) - projectCollateralFeeCollected;

        // Actual collateral allocation for pool creation
        uint poolCollateralAllocation =
            (availableCollateralTokenAmount * (10_000 - _vaultAllocationBps))
                / 10_000;

        uint collateralPerIssuance = currentPrice * availableIssuanceTokenAmount;

        // Check for potential overflow in multiplication
        if (
            collateralPerIssuance > poolCollateralAllocation
                || (currentPrice > 0
                    && availableIssuanceTokenAmount > 0
                    && currentPrice
                        > type(uint).max / availableIssuanceTokenAmount)
        ) {
            collateralAmount = poolCollateralAllocation;
            issuanceAmount = poolCollateralAllocation / currentPrice;
        } else {
            collateralAmount = collateralPerIssuance;
            issuanceAmount = availableIssuanceTokenAmount;
        }
    }

    /// @notice Creates a pool on Pool with the provided collateral and issuance token amounts.
    /// @dev    Creates and initializes a Pool, then adds liquidity to it.
    /// @param  collateralAmount The amount of collateral tokens to add to the pool.
    /// @param  issuanceAmount The amount of issuance tokens to add to the pool.
    function _createPool(
        uint collateralAmount,
        uint issuanceAmount,
        uint160 sqrtPriceX96
    ) internal {
        if (address(poolCreator) == address(0)) {
            revert VM_IQuadraticLaunchpad.FM_BC_Bancor_Launchpad__LM_PoolCreatorNotSet();
        }

        // Transfer tokens to pool creator if needed
        // The pool creator will handle approvals and pool creation
        if (collateralAmount > 0) {
            token().safeTransfer(address(poolCreator), collateralAmount);
        }
        if (issuanceAmount > 0) {
            IERC20(address(issuanceToken))
                .safeTransfer(address(poolCreator), issuanceAmount);
        }

        (address poolAddress, uint128 liquidity, uint amount0, uint amount1) = poolCreator.createPool(
            address(token()),
            address(issuanceToken),
            collateralAmount,
            issuanceAmount,
            sqrtPriceX96
        );

        // Emit event for pool creation
        emit PoolCreated(poolAddress, amount0, amount1, liquidity);
    }

    /// @notice Calculates sqrtPriceX96 for pool initialization.
    /// @dev    Calculates the square root price in Q64.96 format for Pool initialization.
    /// @dev    WARNING: `price` must be normalized to a standard 1e18 unit — NOT PPM² format.
    ///         The raw output of `getStaticPriceForBuying()` is in PPM² and must be divided
    ///         by (1e6 * 1e6) before being passed here. Passing an un-normalized PPM² price
    ///         will produce a wildly incorrect pool price.
    /// @param  price The price of the token.
    /// @return sqrtPriceX96 The square root price in Q64.96 format.
    function _calculateSqrtPriceX96(uint price)
        internal
        pure
        returns (uint160 sqrtPriceX96)
    {
        /*
        Formula:
        sqrtPriceX96 = sqrt(price) * 2^96
        */

        // Validate input price
        if (price == 0) {
            revert VM_IQuadraticLaunchpad.FM_BC_Bancor_Launchpad__InvalidPrice();
        }

        // Additional safety check for extremely large prices
        if (price > type(uint).max / Q96) {
            revert FM_BC_Bancor_Launchpad__PriceTooLarge();
        }

        // The next step in the formula is the square root
        uint sqrtPrice = Math.sqrt(price);

        /*
        2^96 in hexadecimal:
        Q96 = 0x1000000000000000000000000;
        */
        uint sqrtPriceX96Raw = sqrtPrice * Q96;

        // Final safety check to ensure result fits in uint160
        if (sqrtPriceX96Raw > type(uint160).max) {
            revert FM_BC_Bancor_Launchpad__SqrtPriceX96Overflow();
        }

        // casting to 'uint160' is safe because we've verified sqrtPriceX96Raw <= type(uint160).max above
        // forge-lint: disable-next-line(unsafe-typecast)
        sqrtPriceX96 = uint160(sqrtPriceX96Raw);
    }
}
