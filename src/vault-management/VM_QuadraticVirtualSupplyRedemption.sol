// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// Internal Interfaces
import {
    VM_IQuadraticVirtualSupplyRedemption
} from "@vm/interfaces/VM_IQuadraticVirtualSupplyRedemption.sol";
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";
import {VM_IVaultManager} from "@vm/interfaces/VM_IVaultManager.sol";
import {T_IIssuance} from "@token/interfaces/T_IIssuance.sol";

// Internal Dependencies
import {ERC165Upgradeable, CP_Module} from "@cp/CP_Module.sol";

import {B_IBondingCurve, B_BondingCurve} from "@base/B_BondingCurve.sol";
import {
    B_IBondingCurveRedemption,
    B_BondingCurveRedemption
} from "@base/B_BondingCurveRedemption.sol";
import {
    B_IVirtualCollateralSupply,
    B_VirtualCollateralSupply
} from "@base/B_VirtualCollateralSupply.sol";
import {
    B_IVirtualIssuanceSupply,
    B_VirtualIssuanceSupply
} from "@base/B_VirtualIssuanceSupply.sol";
import {B_IQuadraticFormula} from "@base/interfaces/B_IQuadraticFormula.sol";
import {T_Issuance} from "@token/T_Issuance.sol";

// External Interfaces
import {IERC20} from "@oz/token/ERC20/IERC20.sol";
import {IERC20Metadata} from "@oz/token/ERC20/extensions/IERC20Metadata.sol";

// External Dependencies
import {
    ERC165Upgradeable
} from "@oz-up/utils/introspection/ERC165Upgradeable.sol";

// Libraries
import {L_BondingTools} from "@lib/L_BondingTools.sol";
import {SafeERC20} from "@oz/token/ERC20/utils/SafeERC20.sol";

/**
 * @title   Mosaic Bancor Virtual Supply Bonding Curve Funding Manager
 *
 * @notice  This contract enables the issuance and redeeming of tokens on a
 *          bonding curve, using a virtual supply for both the issuance and
 *          the collateral as input. It integrates Aragon's {B_QuadraticFormula}
 *          to manage the calculations for token issuance and redemption rates
 *          based on specified reserve ratios.
 *
 * @dev     Inherits {B_BondingCurve}, {B_BondingCurveRedemption},
 *          {B_VirtualIssuanceSupply}, and
 *          {B_VirtualCollateralSupply}. Implements formulaWrapper
 *          functions for bonding curve calculations using the {B_QuadraticFormula}.
 *          {CP_WorkflowCoordinator} Admin manages configuration such as virtual
 *          supplies and reserve ratios. Ensure interaction adheres to defined
 *          transactional limits and decimal precision requirements to prevent
 *          computational overflows or underflows.
 *
 * @custom:security-contact security@mosaic.build
 *                          In case of any concerns or findings, please refer
 *                          to our Security Policy at mosaic.build/security
 *                          or email us directly!
 *
 * @custom:version 1.1.3
 *
 * @author  Mosaic
 */
contract VM_QuadraticVirtualSupplyRedemption is
    VM_IQuadraticVirtualSupplyRedemption,
    VM_IVaultManager,
    B_VirtualIssuanceSupply,
    B_VirtualCollateralSupply,
    B_BondingCurveRedemption
{
    /// @inheritdoc ERC165Upgradeable
    function supportsInterface(bytes4 interfaceId)
        public
        view
        virtual
        override(
            B_VirtualIssuanceSupply,
            B_VirtualCollateralSupply,
            B_BondingCurveRedemption
        )
        returns (bool supportsInterface_)
    {
        return interfaceId
                == type(VM_IQuadraticVirtualSupplyRedemption).interfaceId
            || interfaceId == type(VM_IVaultManager).interfaceId
            || super.supportsInterface(interfaceId);
    }

    using SafeERC20 for IERC20;

    // -------------------------------------------------------------------------
    // Storage

    /// @dev    The interface of the Bancor Formula used to calculate the issuance and redeeming amount.
    B_IQuadraticFormula public formula;
    /// @dev    Value is used to convert deposit amount to 18 decimals, which is required by the {B_QuadraticFormula}.
    ///         which is required by the Bancor formula.
    uint8 private constant eighteenDecimals = 18;
    /// @dev    Parts per million used for calculation the reserve ratio for the Bancor formula.
    uint32 internal constant PPM = 1_000_000;
    /// @dev    The reserve ratio for buying determines the rate of price growth. It is a measure of the fraction
    ///         of the Token's value that is held in reserve. The value is a number between 0 and 100%,
    ///         expressed in PPM. A higher reserve ratio means slower price growth. See Bancor Formula contract
    ///         for reference.
    uint32 internal reserveRatioForBuying;
    /// @dev    The reserve ratio for selling determines the rate of price growth. It is a measure of the fraction
    ///         of the Token's value that is held in reserve. The value is a number between 0 and 100%,
    ///         expressed in PPM. A higher reserve ratio means slower price growth. See Bancor Formula contract
    ///         for reference.
    uint32 internal reserveRatioForSelling;
    /// @dev    Token that is accepted by this funding manager for deposits.
    IERC20 private _token;
    /// @dev    Token decimals of the Orchestrator token, which is used as collateral and stores within
    ///         implementation for gas saving.
    uint8 internal collateralTokenDecimals;
    /// @dev    Token decimals of the issuance token, which is stored within the implementation for gas saving.
    uint8 internal issuanceTokenDecimals;

    /// @dev    Storage gap for future upgrades.
    uint[50] private __gap;

    // -------------------------------------------------------------------------
    // Modifiers

    /// @dev    Modifier to guarantee the buying and selling functionalities are closed.
    modifier onlyWhenCurveInteractionsAreClosed() {
        _checkCurveInteractionClosedModifier();
        _;
    }

    // -------------------------------------------------------------------------
    // Init Function

    /// @inheritdoc CP_Module
    function init(
        CP_IWorkflowCoordinator orchestrator_,
        Metadata memory metadata,
        bytes memory configData
    ) external virtual override(CP_Module) initializer {
        __Module_init(orchestrator_, metadata);

        address issuanceToken;
        BondingCurveProperties memory bondingCurveProperties;
        address acceptedToken;

        (issuanceToken, bondingCurveProperties, acceptedToken) =
            abi.decode(configData, (address, BondingCurveProperties, address));

        // Set accepted token
        _token = IERC20(acceptedToken);

        // Cache token decimals for collateral
        collateralTokenDecimals = IERC20Metadata(address(_token)).decimals();

        // Set issuance token. This also caches the decimals
        _setIssuanceToken(address(issuanceToken));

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
    }

    // -------------------------------------------------------------------------
    // Public Mutating Functions

    /// @notice Buy tokens on behalf of a specified receiver address. This function is subject
    ///         to a transactional limit, determined by the deposit token's decimal precision and the underlying
    ///         bonding curve algorithm.
    /// @dev    Redirects to the internal function `_buyOrder` by passing the receiver address and deposit amount.
    ///         Important: The {B_QuadraticFormula} has an upper computational limit of (10^38). For tokens with
    ///         18 decimal places, this effectively leaves a maximum allowable deposit amount of (10^20).
    ///         While this is substantially large, it is crucial to be aware of this constraint.
    ///         Transactions exceeding this limit will be reverted.
    /// @param  _receiver The address that will receive the bought tokens.
    /// @param  _depositAmount The amount of collateral token depoisited.
    /// @param  _minAmountOut The minimum acceptable amount the user expects to receive from the transaction.
    function buyFor(address _receiver, uint _depositAmount, uint _minAmountOut)
        public
        virtual
        override(B_BondingCurve, B_IBondingCurve)
        validReceiver(_receiver)
        buyingIsEnabled
    {
        (uint amountIssued, uint collateralFeeAmount) =
            _buyOrder(_receiver, _depositAmount, _minAmountOut);
        _addVirtualIssuanceAmount(amountIssued);
        _addVirtualCollateralAmount(_depositAmount - collateralFeeAmount);
    }

    /// @notice Buy tokens for the sender's address. This function is subject
    ///         to a transactional limit, determined by the deposit token's decimal precision and the underlying
    ///         bonding curve algorithm.
    /// @dev    Redirects to the internal function `_buyOrder` by passing the sender's address and deposit amount.
    ///         Important: The {B_QuadraticFormula} has an upper computational limit of (10^38).
    ///         While this is substantially large, it is crucial to be aware of this constraint.
    ///         Transactions exceeding this limit will be reverted.
    /// @param  _depositAmount The amount of collateral token depoisited.
    /// @param  _minAmountOut The minimum acceptable amount the user expects to receive from the transaction.
    function buy(uint _depositAmount, uint _minAmountOut)
        public
        virtual
        override(B_BondingCurve, B_IBondingCurve)
        buyingIsEnabled
    {
        buyFor(_msgSender(), _depositAmount, _minAmountOut);
    }

    /// @notice Redeem tokens and direct the proceeds to a specified receiver address. This function is subject
    ///         to a transactional limit, determined by the issuing token's decimal precision and the underlying
    ///         bonding curve algorithm.
    /// @dev    Redirects to the internal function `_sellOrder` by passing the receiver address and deposit amount.
    ///         Important: The {B_QuadraticFormula} has an upper computational limit of (10^26). For tokens with
    ///         18 decimal places, this effectively leaves a maximum allowable deposit amount of (10^8), or
    ///         100,000,000. Transactions exceeding this limit will be reverted.
    /// @param  _receiver The address that will receive the redeemed tokens.
    /// @param  _depositAmount The amount of issued token to deposited.
    /// @param  _minAmountOut The minimum acceptable amount the user expects to receive from the transaction.
    function sellTo(address _receiver, uint _depositAmount, uint _minAmountOut)
        public
        virtual
        override(B_BondingCurveRedemption)
        validReceiver(_receiver)
        sellingIsEnabled
    {
        (uint redeemAmount, uint issuanceFeeAmount) =
            _sellOrder(_receiver, _depositAmount, _minAmountOut);
        _subVirtualIssuanceAmount(_depositAmount - issuanceFeeAmount);
        _subVirtualCollateralAmount(redeemAmount);
    }

    /// @notice Redeem collateral for the sender's address. This function is subject
    ///         to a transactional limit, determined by the issuing token's decimal precision and the underlying
    ///         bonding curve algorithm.
    /// @dev    Redirects to the internal function `_sellOrder` by passing the sender's address and deposit amount.
    ///         Important: The {B_QuadraticFormula} has an upper computational limit of (10^26). For tokens with
    ///         18 decimal places, this effectively leaves a maximum allowable deposit amount of (10^8), or
    ///         100,000,000. Transactions exceeding this limit will be reverted.
    /// @param  _depositAmount The amount of issued token depoisited.
    /// @param  _minAmountOut The minimum acceptable amount the user expects to receive from the transaction.
    function sell(uint _depositAmount, uint _minAmountOut)
        public
        virtual
        override(B_BondingCurveRedemption)
        sellingIsEnabled
    {
        sellTo(_msgSender(), _depositAmount, _minAmountOut);
    }

    // -------------------------------------------------------------------------
    // Public Data Query Functions

    /// @inheritdoc VM_IQuadraticVirtualSupplyRedemption
    function getReserveRatioForBuying()
        external
        view
        returns (uint32 reserveRatioForBuying_)
    {
        return reserveRatioForBuying;
    }

    /// @inheritdoc VM_IQuadraticVirtualSupplyRedemption
    function getReserveRatioForSelling()
        external
        view
        returns (uint32 reserveRatioForSelling_)
    {
        return reserveRatioForSelling;
    }

    /// @notice Calculates and returns the static price for buying the issuance token.
    ///         The return value is formatted in PPM.
    /// @dev    Calculates the static price for either selling or buying the issuance token,
    ///         based on the provided issuance token supply, collateral supply, and buy or sell reserve ratio.
    ///         Note: The reserve ratio specifies whether the sell or buy price is returned.
    ///         The formula used is: PPM * PPM * collateralSupply / (issuanceTokenSupply * reserveRatio).
    ///         The formula is based on Aragon's BatchedBancorMarketMaker, which can be found here:
    ///         https://github.com/AragonBlack/fundraising/blob/5ad1332955bab9d36cfad345ae92b7ad7dc0bdbe/apps/batched-bancor-market-maker/contracts/BatchedBancorMarketMaker.sol#L415
    /// @return staticPriceForBuying_ The static price for buying the issuance token.
    function getStaticPriceForBuying()
        external
        view
        override(B_BondingCurve, B_IBondingCurve)
        returns (uint staticPriceForBuying_)
    {
        return (uint(PPM)
                * uint(PPM)
                * L_BondingTools._convertAmountToRequiredDecimal(
                virtualCollateralSupply,
                collateralTokenDecimals,
                eighteenDecimals
            ))
            / (L_BondingTools._convertAmountToRequiredDecimal(
                    virtualIssuanceSupply,
                    issuanceTokenDecimals,
                    eighteenDecimals
                )
                * uint(reserveRatioForBuying));
    }

    /// @notice Calculates and returns the static price for selling the issuance token.
    ///         The return value is formatted in PPM.
    /// @return staticPriceForSelling_ The static price for selling the issuance token.
    function getStaticPriceForSelling()
        external
        view
        override(B_BondingCurveRedemption)
        returns (uint staticPriceForSelling_)
    {
        return (uint(PPM)
                * uint(PPM)
                * L_BondingTools._convertAmountToRequiredDecimal(
                    virtualCollateralSupply,
                    collateralTokenDecimals,
                    eighteenDecimals
                ))
            / (L_BondingTools._convertAmountToRequiredDecimal(
                    virtualIssuanceSupply,
                    issuanceTokenDecimals,
                    eighteenDecimals
                )
                * uint(reserveRatioForSelling));
    }

    /// @inheritdoc VM_IVaultManager
    function token() public view virtual returns (IERC20 token_) {
        return _token;
    }

    // -------------------------------------------------------------------------
    // OnlyOrchestrator Functions

    /// @inheritdoc VM_IVaultManager
    function transferOrchestratorToken(address to_, uint amount_)
        external
        virtual
        onlyPaymentClient
    {
        if (
            amount_
                > token().balanceOf(address(this))
                    - projectCollateralFeeCollected
        ) {
            revert InvalidOrchestratorTokenWithdrawAmount();
        }
        token().safeTransfer(to_, amount_);

        emit TransferOrchestratorToken(to_, amount_);
    }

    /// @inheritdoc B_IVirtualIssuanceSupply
    function setVirtualIssuanceSupply(uint virtualSupply_)
        external
        virtual
        override(B_VirtualIssuanceSupply)
        onlyOrchestratorAdmin
        onlyWhenCurveInteractionsAreClosed
    {
        _setVirtualIssuanceSupply(virtualSupply_);
    }

    /// @inheritdoc B_IVirtualCollateralSupply
    function setVirtualCollateralSupply(uint virtualSupply_)
        external
        virtual
        override(B_VirtualCollateralSupply)
        onlyOrchestratorAdmin
        onlyWhenCurveInteractionsAreClosed
    {
        _setVirtualCollateralSupply(virtualSupply_);
    }

    /// @inheritdoc VM_IQuadraticVirtualSupplyRedemption
    function setReserveRatioForBuying(uint32 reserveRatio_)
        external
        virtual
        onlyOrchestratorAdmin
        onlyWhenCurveInteractionsAreClosed
    {
        _setReserveRatioForBuying(reserveRatio_);
    }

    /// @inheritdoc VM_IQuadraticVirtualSupplyRedemption
    function setReserveRatioForSelling(uint32 reserveRatio_)
        external
        virtual
        onlyOrchestratorAdmin
        onlyWhenCurveInteractionsAreClosed
    {
        _setReserveRatioForSelling(reserveRatio_);
    }

    // -------------------------------------------------------------------------
    // Upstream Function Implementations

    /// @dev    Calculates the amount of tokens to mint for a given deposit amount using the {B_QuadraticFormula}.
    ///         This internal function is an override of {B_BondingCurve}'s abstract function.
    ///         It handles decimal conversions and calculations through the bonding curve.
    /// @param  depositAmount_ The amount of collateral deposited to purchase tokens.
    /// @return mintAmount_ The amount of tokens that will be minted.
    function _issueTokensFormulaWrapper(uint depositAmount_)
        internal
        view
        override(B_BondingCurve)
        returns (uint mintAmount_)
    {
        // Calculate mint amount through bonding curve
        uint decimalConvertedMintAmount = formula.calculatePurchaseReturn(
            // decimalConvertedVirtualIssuanceSupply
            L_BondingTools._convertAmountToRequiredDecimal(
                virtualIssuanceSupply, issuanceTokenDecimals, eighteenDecimals
            ),
            // decimalConvertedVirtualCollateralSupply
            L_BondingTools._convertAmountToRequiredDecimal(
                virtualCollateralSupply,
                collateralTokenDecimals,
                eighteenDecimals
            ),
            reserveRatioForBuying,
            // decimalConvertedDepositAmount
            L_BondingTools._convertAmountToRequiredDecimal(
                depositAmount_, collateralTokenDecimals, eighteenDecimals
            )
        );
        // Convert mint amount to issuing token decimals
        mintAmount_ = L_BondingTools._convertAmountToRequiredDecimal(
            decimalConvertedMintAmount, eighteenDecimals, issuanceTokenDecimals
        );
    }

    /// @dev    Calculates the amount of collateral to be received when redeeming a given amount of tokens.
    ///         This internal function is an override of {B_BondingCurveRedemption}'s abstract function.
    ///         It handles decimal conversions and calculations through the bonding curve. Note the {B_QuadraticFormula}
    ///         assumes 18 decimals for all tokens.
    /// @param  depositAmount_ The amount of tokens to be redeemed for collateral.
    /// @return redeemAmount_ The amount of collateral that will be received.
    function _redeemTokensFormulaWrapper(uint depositAmount_)
        internal
        view
        override(B_BondingCurveRedemption)
        returns (uint redeemAmount_)
    {
        // Calculate redeem amount through bonding curve
        uint decimalConvertedRedeemAmount = formula.calculateSaleReturn(
            // decimalConvertedVirtualIssuanceSupply
            L_BondingTools._convertAmountToRequiredDecimal(
                virtualIssuanceSupply, issuanceTokenDecimals, eighteenDecimals
            ),
            // decimalConvertedVirtualCollateralSupply
            L_BondingTools._convertAmountToRequiredDecimal(
                virtualCollateralSupply,
                collateralTokenDecimals,
                eighteenDecimals
            ),
            reserveRatioForSelling,
            // decimalConvertedDepositAmount
            L_BondingTools._convertAmountToRequiredDecimal(
                depositAmount_, issuanceTokenDecimals, eighteenDecimals
            )
        );

        // Convert redeem amount to collateral decimals
        redeemAmount_ = L_BondingTools._convertAmountToRequiredDecimal(
            decimalConvertedRedeemAmount,
            eighteenDecimals,
            collateralTokenDecimals
        );
    }

    // -------------------------------------------------------------------------
    // Internal Functions

    /// @dev    Sets the issuance token for the Bonding Curve Funding Manager.
    ///         This function overrides the internal function set in {B_BondingCurve}, adding
    ///         an input validation specific for the {B_QuadraticFormula} utilizing implementation, after which
    ///         it updates the `issuanceToken` state variable and caches the decimals as `issuanceTokenDecimals`.
    /// @param  issuanceToken_ The token which will be issued by the Bonding Curve.
    function _setIssuanceToken(address issuanceToken_)
        internal
        override(B_BondingCurve)
    {
        uint8 _decimals = IERC20Metadata(issuanceToken_).decimals();
        // An input verification is needed here since the Bancor formula, which determines the
        // issuance price, utilizes PPM for its computations. This leads to a precision loss
        // that's too significant to be acceptable for tokens with fewer than 7 decimals.
        if (_decimals < 7 || _decimals < collateralTokenDecimals) {
            revert Module__VM_QuadraticVirtualSupplyRedemption__InvalidTokenDecimal();
        }
        issuanceToken = T_IIssuance(issuanceToken_);
        issuanceTokenDecimals = _decimals;
        emit IssuanceTokenSet(issuanceToken_, _decimals);
    }

    /// @dev    Internal function to directly set the virtual collateral supply to a new value.
    /// @param  virtualSupply_ The new value to set for the virtual collateral supply.
    function _setVirtualCollateralSupply(uint virtualSupply_)
        internal
        override(B_VirtualCollateralSupply)
    {
        super._setVirtualCollateralSupply(virtualSupply_);
    }

    /// @dev    Internal function to directly set the virtual issuance supply to a new value.
    ///         Virtual supply cannot be zero, or result in rounded down being zero when conversion
    ///         is done for use in the Bancor Formulat.
    /// @param  virtualSupply_ The new value to set for the virtual issuance supply.
    function _setVirtualIssuanceSupply(uint virtualSupply_)
        internal
        override(B_VirtualIssuanceSupply)
    {
        uint minSupplyScaleFactor;
        uint decimals = issuanceTokenDecimals;

        // If the issuance token has 18 or fewer decimals, we leave the minSupplyScaleFactor at 0,
        // such that 10**0 equals 1.
        // If the issuance token has more than 18 decimals, we calculate the difference and
        // store it in minSupplyScaleFactor.
        if (decimals > 18) {
            minSupplyScaleFactor = decimals - 18;
        }
        // Check if virtual supply is big enough to ensure compatibility with relative issuance
        // token decimal and conversion to 18 decimals done in L_BondingTools._convertAmountToRequiredDecimal()
        // so it will not result in a round down 0 value
        if (virtualSupply_ < 10 ** minSupplyScaleFactor) {
            revert Module__VirtualIssuanceSupplyBase__VirtualSupplyCannotBeZero();
        }

        super._setVirtualIssuanceSupply(virtualSupply_);
    }

    /// @dev    Sets the reserve ratio for buying tokens.
    ///         The function will revert if the ratio is greater than the constant PPM.
    /// @param  _reserveRatio The reserve ratio to be set for buying tokens. Must be <= PPM.
    function _setReserveRatioForBuying(uint32 _reserveRatio) internal {
        _validateReserveRatio(_reserveRatio);
        emit BuyReserveRatioSet(_reserveRatio, reserveRatioForBuying);
        reserveRatioForBuying = _reserveRatio;
    }

    /// @dev    Sets the reserve ratio for selling tokens.
    ///         Similar to its counterpart for buying, this function sets the reserve ratio for selling tokens.
    ///         The function will revert if the ratio is greater than the constant PPM.
    /// @param  _reserveRatio The reserve ratio to be set for selling tokens. Must be <= PPM.
    function _setReserveRatioForSelling(uint32 _reserveRatio) internal {
        _validateReserveRatio(_reserveRatio);
        emit SellReserveRatioSet(_reserveRatio, reserveRatioForSelling);
        reserveRatioForSelling = _reserveRatio;
    }

    /// @dev    Validates the reserve ratio for buying and selling.
    ///         The function will revert if the ratio is greater than the constant PPM.
    /// @param  _reserveRatio The reserve ratio to be validated. Must be <= PPM.
    function _validateReserveRatio(uint32 _reserveRatio) internal pure {
        if (_reserveRatio == 0 || _reserveRatio > PPM) {
            revert Module__VM_QuadraticVirtualSupplyRedemption__InvalidReserveRatio();
        }
    }

    /// @dev    Checks if the buy and sell functionality is closed.
    function _checkCurveInteractionClosedModifier() internal view {
        if (buyIsOpen == true || sellIsOpen == true) {
            revert Module__VM_QuadraticVirtualSupplyRedemption__CurveInteractionsMustBeClosed();
        }
    }

    // -------------------------------------------------------------------------
    // Overridden Internal Functions

    /// @inheritdoc B_BondingCurve
    function _processCollateralTokensForBuyOperation(uint _amount)
        internal
        virtual
        override
    {
        // This function is not used in this implementation.
    }

    /// @notice Handles issuance tokens by minting them to the receiver.
    /// @param  _receiver The address that will receive the bought tokens.
    /// @param  _issuanceTokenAmount The amount of issuance tokens to handle.
    function _handleIssuanceTokensAfterBuy(
        address _receiver,
        uint _issuanceTokenAmount
    ) internal virtual override {
        _mint(_receiver, _issuanceTokenAmount);
    }

    /// @notice Handles collateral tokens by transferring them to the receiver.
    /// @param  _receiver The address that will receive the collateral tokens.
    /// @param  _collateralTokenAmount The amount of collateral tokens to handle.
    function _handleCollateralTokensAfterSell(
        address _receiver,
        uint _collateralTokenAmount
    ) internal virtual override {
        token().safeTransfer(_receiver, _collateralTokenAmount);
    }
}
