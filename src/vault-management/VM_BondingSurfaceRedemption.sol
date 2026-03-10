// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// Internal
import {CP_Module} from "@cp/CP_Module.sol";
import {B_BondingCurveRedemption} from "@base/B_BondingCurveRedemption.sol";
import {B_BondingCurve} from "@base/B_BondingCurve.sol";
import {L_FixedPointMath} from "@lib/L_FixedPointMath.sol";
import {B_IBondingCurve} from "@base/interfaces/B_IBondingCurve.sol";
import {
    B_IBondingCurveRedemption
} from "@base/interfaces/B_IBondingCurveRedemption.sol";
import {
    VM_IBondingSurfaceRedemption,
    VM_IVaultManager
} from "@vm/interfaces/VM_IBondingSurfaceRedemption.sol";
import {PR_IRepayer} from "@pr/interfaces/PR_IRepayer.sol";
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";
import {
    B_IBondingSurfaceFormula
} from "@base/interfaces/B_IBondingSurfaceFormula.sol";
import {AG_IAuthorizer} from "@ag/interfaces/AG_IAuthorizer.sol";

// External
import {IERC20} from "@oz/token/ERC20/IERC20.sol";
import {IERC20Metadata} from "@oz/token/ERC20/extensions/IERC20Metadata.sol";
import {
    ERC165Upgradeable
} from "@oz-up/utils/introspection/ERC165Upgradeable.sol";
import {SafeERC20} from "@oz/token/ERC20/utils/SafeERC20.sol";

/**
 * @title   Mosaic Redeeming Bonding Surface Bonding Curve Funding Manager
 *
 * @notice  This contract enables the issuance and redemption of tokens on a
 *          bonding curve.
 *
 * @dev     This contract inherits functionalties from the contracts:
 *              - B_BondingCurve
 *              - B_BondingCurveRedemption
 *              - Repayer
 *          The contract should be used by the orchestrator admin or manager
 *          to manage all the configuration for the bonding curve as well as the
 *          opening and closing of the issuance and redeeming functionalities.
 *          The contract implements the formulaWrapper functions enforced by
 *          using the Bonding Surface formula to calculate the issuance/
 *          redemption rate.
 *
 * @custom:security-contact security@mosaic.build
 *                          In case of any concerns or findings, please refer to
 *                          our Security Policy at mosaic.build/security or
 *                          email us directly!
 *
 * @custom:version  v1.0.1
 *
 * @custom:mosaic-standard-version    v0.1.0
 *
 * @author  Mosaic
 */
contract VM_BondingSurfaceRedemption is
    B_BondingCurveRedemption,
    VM_IBondingSurfaceRedemption
{
    /// @inheritdoc ERC165Upgradeable
    function supportsInterface(bytes4 interfaceId_)
        public
        view
        virtual
        override(B_BondingCurveRedemption)
        returns (bool supportsInterface_)
    {
        return interfaceId_ == type(VM_IBondingSurfaceRedemption).interfaceId
            || interfaceId_ == type(VM_IVaultManager).interfaceId
            || super.supportsInterface(interfaceId_);
    }

    using SafeERC20 for IERC20;

    // ========================================================================
    // Storage

    /// @notice Minimum collateral reserve.
    /// @dev    Should not be changed after initialization.
    uint public MIN_RESERVE;

    /// @notice The interface of the Formula used to calculate the issuance and
    ///         redeeming amount.
    B_IBondingSurfaceFormula internal _formula;
    /// @notice Token that is accepted by this funding manager for deposits.
    IERC20 internal _token;
    /// @notice The amount of capital that is needed to operate the protocol
    ///         according to market size and conditions.
    uint internal _capitalRequired;
    /// @notice Base price multiplier in the bonding curve formula.
    uint internal _basePriceMultiplier;
    /// @notice The base price to capital ratio.
    /// @dev    (basePriceMultiplier / capitalRequired).
    uint internal _basePriceToCapitalRatio;

    /// @notice Storage gap for future upgrades.
    uint[50] private __gap;

    // ========================================================================
    // Init Function

    /// @inheritdoc CP_Module
    function init(
        CP_IWorkflowCoordinator orchestrator_,
        Metadata memory metadata_,
        bytes memory configData_
    ) external virtual override(CP_Module) initializer {
        address issuanceToken;
        address acceptedToken;
        BondingCurveProperties memory bondingCurveProperties;

        (issuanceToken, acceptedToken, bondingCurveProperties) =
            abi.decode(configData_, (address, address, BondingCurveProperties));

        __Module_init(orchestrator_, metadata_);
        __VM_BondingSurfaceRedemption_Init(
            issuanceToken, acceptedToken, bondingCurveProperties
        );
    }

    /// @notice Initializes the Redeeming Bonding Surface Contract.
    /// @dev    Only callable during the initialization.
    /// @param  issuanceToken_ The token that is used to issue bonds.
    /// @param  acceptedToken_ The token that is accepted as collateral.
    /// @param  bondingCurveProperties_ The properties of the bonding curve.
    function __VM_BondingSurfaceRedemption_Init(
        address issuanceToken_,
        address acceptedToken_,
        BondingCurveProperties memory bondingCurveProperties_
    ) internal onlyInitializing {
        // Set collateral token.
        _token = IERC20(acceptedToken_);

        // MIN_RESERVE is in relation to the decimals of the
        // workflow's collateral token.
        MIN_RESERVE = 10 ** IERC20Metadata(address(_token)).decimals();

        // Set issuance token. This also caches the decimals.
        _setIssuanceToken(address(issuanceToken_));

        // Check for valid Bonding Surface formula contract.
        if (!ERC165Upgradeable(bondingCurveProperties_.formula)
                .supportsInterface(type(B_IBondingSurfaceFormula).interfaceId))
        {
            revert VM_IBondingSurfaceRedemption.VM_BondingSurfaceRedemption__InvalidBondingSurfaceFormula();
        }
        // Set formula contract.
        _formula = B_IBondingSurfaceFormula(bondingCurveProperties_.formula);

        // Set Bonding Curve Properties.
        _setCapitalRequired(bondingCurveProperties_.capitalRequired);
        _setBasePriceMultiplier(bondingCurveProperties_.basePriceMultiplier);
        _setBuyFee(bondingCurveProperties_.buyFee);
        _setSellFee(bondingCurveProperties_.sellFee);

        // Set buying functionality to open if true.
        // By default buying is false.
        buyIsOpen = bondingCurveProperties_.buyIsOpen;
        // Set selling functionality to open if true.
        // By default selling is false.
        sellIsOpen = bondingCurveProperties_.sellIsOpen;

        emit OrchestratorTokenSet(
            acceptedToken_, IERC20Metadata(address(_token)).decimals()
        );
    }

    // ========================================================================
    // Public Getter Functions

    /// @inheritdoc B_IBondingCurve
    function getStaticPriceForBuying()
        external
        view
        override(B_BondingCurve, B_IBondingCurve)
        returns (uint staticPriceForBuying_)
    {
        return _formula.spotPrice(
            _getCapitalAvailable(), _capitalRequired, _basePriceMultiplier
        );
    }

    /// @inheritdoc B_IBondingCurveRedemption
    /// @dev    The return value is formatted in PPM.
    function getStaticPriceForSelling()
        external
        view
        override(B_BondingCurveRedemption, B_IBondingCurveRedemption)
        returns (uint staticPriceForSelling_)
    {
        return _formula.spotPrice(
            _getCapitalAvailable(), _capitalRequired, _basePriceMultiplier
        );
    }

    /// @inheritdoc VM_IBondingSurfaceRedemption
    function getBondingSurfaceFormula()
        external
        view
        returns (address formula_)
    {
        return address(_formula);
    }

    /// @inheritdoc VM_IBondingSurfaceRedemption
    function getCapitalRequired()
        external
        view
        returns (uint capitalRequired_)
    {
        return _capitalRequired;
    }

    /// @inheritdoc VM_IBondingSurfaceRedemption
    function getBasePriceMultiplier()
        external
        view
        returns (uint basePriceMultiplier_)
    {
        return _basePriceMultiplier;
    }

    /// @inheritdoc VM_IBondingSurfaceRedemption
    function getBasePriceToCapitalRatio()
        external
        view
        returns (uint basePriceToCapitalRatio_)
    {
        return _basePriceToCapitalRatio;
    }

    /// @inheritdoc VM_IBondingSurfaceRedemption
    function calculateBasePriceToCapitalRatio(
        uint capitalRequired_,
        uint basePriceMultiplier_
    ) external pure returns (uint basePriceTocaptialRatio_) {
        return _calculateBasePriceToCapitalRatio(
            capitalRequired_, basePriceMultiplier_
        );
    }

    // ------------------------------------------------------------------------
    // Getter -  IFundingManager Functions

    /// @inheritdoc VM_IVaultManager
    function token()
        public
        view
        override(VM_IVaultManager)
        returns (IERC20 token_)
    {
        return _token;
    }

    // ========================================================================
    // Mutating Functions

    // ------------------------------------------------------------------------
    // Mutating - OnlyOrchestratorAdmin Functions

    /// @inheritdoc VM_IBondingSurfaceRedemption
    function setCapitalRequired(uint newCapitalRequired_)
        public
        virtual
        onlyOrchestratorAdmin
    {
        _setCapitalRequired(newCapitalRequired_);
    }

    /// @inheritdoc VM_IBondingSurfaceRedemption
    function setBasePriceMultiplier(uint newBasePriceMultiplier_)
        public
        virtual
        onlyOrchestratorAdmin
    {
        _setBasePriceMultiplier(newBasePriceMultiplier_);
    }

    // ------------------------------------------------------------------------
    // Mutating - OnlyPaymentClient Functions

    /// @inheritdoc VM_IVaultManager
    function transferOrchestratorToken(address to_, uint amount_)
        external
        virtual
        override(VM_IVaultManager)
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

        if (MIN_RESERVE > token().balanceOf(address(this))) {
            revert VM_BondingSurfaceRedemption__MinReserveReached();
        }

        emit TransferOrchestratorToken(to_, amount_);
    }

    // ========================================================================
    // Internal Functions

    /// @notice Returns the collateral available in this contract,
    ///         subtracted by the fee collected.
    /// @return capitalAvailable_ Capital available in contract.
    function _getCapitalAvailable()
        internal
        view
        returns (uint capitalAvailable_)
    {
        return _token.balanceOf(address(this)) - projectCollateralFeeCollected;
    }

    /// @notice Set the capital required state used in the bonding curve
    ///         calculations.
    /// @dev    newCapitalRequired_ cannot be zero.
    /// @param  newCapitalRequired_ the new capital that is required.
    function _setCapitalRequired(uint newCapitalRequired_) internal {
        if (newCapitalRequired_ == 0) {
            revert VM_BondingSurfaceRedemption__InvalidInputAmount();
        }
        emit CapitalRequiredChanged(_capitalRequired, newCapitalRequired_);
        _capitalRequired = newCapitalRequired_;
        _updateVariables();
    }

    /// @notice Sets the base price multiplier.
    /// @dev    Reverts if newBasePriceMultiplier_ is zero.
    /// @param  newBasePriceMultiplier_ The new base price multiplier.
    function _setBasePriceMultiplier(uint newBasePriceMultiplier_) internal {
        if (newBasePriceMultiplier_ == 0) {
            revert VM_BondingSurfaceRedemption__InvalidInputAmount();
        }
        emit BasePriceMultiplierChanged(
            _basePriceMultiplier, newBasePriceMultiplier_
        );
        _basePriceMultiplier = newBasePriceMultiplier_;
        _updateVariables();
    }

    /// @notice Precomputes and sets the price multiplier to capital ratio.
    function _updateVariables() internal {
        uint newBasePriceToCapitalRatio = _calculateBasePriceToCapitalRatio(
            _capitalRequired, _basePriceMultiplier
        );
        emit BasePriceToCapitalRatioChanged(
            _basePriceToCapitalRatio, newBasePriceToCapitalRatio
        );
        _basePriceToCapitalRatio = newBasePriceToCapitalRatio;
    }

    /// @notice Internal function which calculates the price multiplier to
    ///         capital ratio.
    /// @dev    Reverts if the ratio is higher than 1e36.
    /// @param  capitalRequired_ The capital required.
    /// @param  basePriceMultiplier_ The base price multiplier.
    /// @return basePriceToCapitalRatio_ The calculated price to capital ratio.
    function _calculateBasePriceToCapitalRatio(
        uint capitalRequired_,
        uint basePriceMultiplier_
    ) internal pure returns (uint basePriceToCapitalRatio_) {
        basePriceToCapitalRatio_ = L_FixedPointMath.fdiv(
            basePriceMultiplier_, capitalRequired_, L_FixedPointMath.WAD
        );
        if (basePriceToCapitalRatio_ > 1e36) {
            revert VM_BondingSurfaceRedemption__InvalidInputAmount();
        }
    }

    // ------------------------------------------------------------------------
    // Internal - Upstream Function Implementations

    /// @notice Calculates the amount of tokens to mint for a given deposit
    ///         amount using the formula contract.
    /// @dev    This internal function is an override of B_BondingCurve's
    ///         virtual function.
    /// @param  depositAmount_ The amount of collateral deposited to
    ///         purchase tokens.
    /// @return mintAmount_ The amount of tokens that will be minted.
    function _issueTokensFormulaWrapper(uint depositAmount_)
        internal
        view
        override(B_BondingCurve)
        returns (uint mintAmount_)
    {
        uint capitalAvailable = _getCapitalAvailable();
        if (capitalAvailable == 0) {
            revert VM_BondingSurfaceRedemption__NoCapitalAvailable();
        }

        mintAmount_ = _formula.tokenOut(
            depositAmount_, capitalAvailable, _basePriceToCapitalRatio
        );
    }

    /// @notice Calculates the amount of collateral to be received when
    ///         redeeming a given amount of tokens.
    /// @dev    This internal function is an override of
    ///         B_BondingCurveRedemption's virtual function.
    /// @param  depositAmount_ The amount of tokens to be redeemed for
    ///         collateral.
    /// @return redeemAmount_ The amount of collateral that will be received.
    function _redeemTokensFormulaWrapper(uint depositAmount_)
        internal
        view
        override(B_BondingCurveRedemption)
        returns (uint redeemAmount_)
    {
        // Subtract fee collected from capital held by contract.
        uint capitalAvailable = _getCapitalAvailable();
        if (capitalAvailable == 0) {
            revert VM_BondingSurfaceRedemption__NoCapitalAvailable();
        }
        redeemAmount_ = _formula.tokenIn(
            depositAmount_, capitalAvailable, _basePriceToCapitalRatio
        );

        // The asset pool must never be empty.
        if (capitalAvailable - redeemAmount_ < MIN_RESERVE) {
            revert VM_BondingSurfaceRedemption__MinReserveReached();
        }
    }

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
