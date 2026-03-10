// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// Internal
import {CP_Module} from "@cp/CP_Module.sol";
import {VM_BondingSurfaceRedemption} from "@vm/VM_BondingSurfaceRedemption.sol";
import {B_BondingCurveRedemption} from "@base/B_BondingCurveRedemption.sol";
import {B_BondingCurve} from "@base/B_BondingCurve.sol";
import {L_FixedPointMath} from "@lib/L_FixedPointMath.sol";
import {
    VM_QuadraticVirtualSupplyRedemption
} from "@vm/VM_QuadraticVirtualSupplyRedemption.sol";
import {B_IBondingCurve} from "@base/interfaces/B_IBondingCurve.sol";
import {
    B_IBondingCurveRedemption
} from "@base/interfaces/B_IBondingCurveRedemption.sol";
import {
    VM_IBondingSurfaceRedemption
} from "@vm/interfaces/VM_IBondingSurfaceRedemption.sol";
import {
    VM_IBondingSurfaceRestricted
} from "@vm/interfaces/VM_IBondingSurfaceRestricted.sol";
import {PR_IRepayer} from "@pr/interfaces/PR_IRepayer.sol";
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";
import {VM_IVaultManager} from "@vm/interfaces/VM_IVaultManager.sol";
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
 * @title   Mosaic Redeeming Restricted Repayer Seizable Bonding
 *          Surface Bonding Curve Funding Manager
 *
 * @notice  This contract enables the issuance and redeeming of tokens on a
 *          bonding curve.
 *
 * @dev     This contract inherits functionalties from the contracts:
 *              - B_BondingCurve
 *              - B_BondingCurveRedemption
 *              - Repayer
 *          The contract should be used by the orchestrator admin to manage all
 *          the configuration for the bonding curve as well as the opening and
 *          closing of the issuance and redemption functionalities.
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
contract VM_BondingSurfaceRestricted is
    VM_IBondingSurfaceRestricted,
    VM_BondingSurfaceRedemption
{
    using SafeERC20 for IERC20;

    /// @inheritdoc ERC165Upgradeable
    function supportsInterface(bytes4 interfaceId_)
        public
        view
        virtual
        override(VM_BondingSurfaceRedemption)
        returns (bool supportsInterface_)
    {
        return interfaceId_ == type(VM_IBondingSurfaceRestricted).interfaceId
            || interfaceId_ == type(PR_IRepayer).interfaceId
            || super.supportsInterface(interfaceId_);
    }

    // ========================================================================
    // Constants

    /// @notice Max seizable amount is 1% expressed in BPS.
    uint64 public constant MAX_SEIZE = 100;
    /// @notice Max fee for selling is 1% expressed in BPS.
    uint64 public constant MAX_FEE = 100;
    /// @notice Time interval between seizes.
    uint64 public constant SEIZE_DELAY = 7 days;
    /// @notice Role associated with the managing of the bonding curve values.
    bytes32 public constant RISK_MANAGER_ROLE = "RISK_MANAGER";
    /// @notice Role associated with the managing of setting withdraw addresses
    ///         and setting the fee.
    bytes32 public constant COVER_MANAGER_ROLE = "COVER_MANAGER";
    /// @notice Role that can use buy and sell regardless wether these
    ///         functions are restricted or not
    bytes32 public constant CURVE_INTERACTION_ROLE = "CURVE_USER";

    // ========================================================================
    // Storage

    /// @notice Repayable amount collateral which can be pulled from the
    ///         contract by the liquidity vault controller.
    uint internal _repayableAmount;
    /// @notice The current seize percentage expressed in BPS.
    uint64 internal _currentSeize;
    /// @notice Address of the liquidity vault controller who has access to the
    ///         collateral held by the funding manager through the Repayer
    ///         through the Repayer functionality.
    address internal _liquidityVaultController;
    /// @notice Tracks last seize timestamp to determine eligibility for
    ///         subsequent seizures based on SEIZE_DELAY.
    uint internal _lastSeizeTimestamp;
    /// @notice Address of the reserve pool.
    address internal _tokenVault;
    /// @notice Restricts buying and selling functionalities to specific role.
    bool internal _buyAndSellIsRestricted;

    /// @notice Storage gap for future upgrades.
    uint[50] private __gap;

    // ========================================================================
    // Modifiers

    /// @notice Modifier to ensure buy and sell restrictions are met.
    modifier onlyIfNotBuyAndSellRestricted() {
        _onlyIfNotBuyAndSellRestrictedModifier();
        _;
    }

    /// @notice Modifier to ensure only the LiquidityVaultController can call
    ///         the function.
    modifier onlyLiquidityVaultController() {
        _ensureOnlyLiquidityVaultController();
        _;
    }

    // ========================================================================
    // Init Function

    /// @inheritdoc CP_Module
    function init(
        CP_IWorkflowCoordinator orchestrator_,
        Metadata memory metadata_,
        bytes memory configData_
    ) external override(VM_BondingSurfaceRedemption) initializer {
        __Module_init(orchestrator_, metadata_);

        address issuanceToken;
        address acceptedToken;
        BondingCurveProperties memory bondingCurveProperties;
        address liquidityVaultController;
        uint64 newSeize;
        // Indicates whether buying and selling is restricted to the
        // CURVE_INTERACTION_ROLE or open to anyone.
        bool buyAndSellIsRestricted;

        (
            issuanceToken,
            acceptedToken,
            bondingCurveProperties,
            liquidityVaultController,
            newSeize,
            buyAndSellIsRestricted
        ) =
            abi.decode(
                configData_,
                (
                    address,
                    address,
                    BondingCurveProperties,
                    address,
                    uint64,
                    bool
                )
            );
        __Module_init(orchestrator_, metadata_);
        __VM_BondingSurfaceRedemption_Init(
            issuanceToken, acceptedToken, bondingCurveProperties
        );
        __VM_BondingSurfaceRestricted_Init(
            liquidityVaultController, newSeize, buyAndSellIsRestricted
        );
    }

    /// @notice Initializes the  Redeeming Restricted Repayer Seizable Bonding
    /// Surface Contract.
    /// @dev    Only callable during the initialization.
    /// @param  liquidityVaultController_ The address of the
    ///         LiquidityVaultController.
    /// @param  newSeize_ The new seize value.
    /// @param  buyAndSellIsRestricted_ Whether buy and sell is restricted.
    function __VM_BondingSurfaceRestricted_Init(
        address liquidityVaultController_,
        uint64 newSeize_,
        bool buyAndSellIsRestricted_
    ) internal onlyInitializing {
        _liquidityVaultController = liquidityVaultController_;

        // Set buy and sell restriction to restricted if true. By default buy
        // and sell are unrestricted.
        _buyAndSellIsRestricted = buyAndSellIsRestricted_;

        _setSeize(newSeize_);
    }

    // ========================================================================
    // Public Getter Functions

    /// @inheritdoc VM_IBondingSurfaceRestricted
    function getSeizableAmount() public view returns (uint amount_) {
        uint currentBalance = _getCapitalAvailable();

        return (currentBalance * _currentSeize) / BPS;
    }

    /// @inheritdoc VM_IBondingSurfaceRestricted
    function getCurrentSeize() public view returns (uint64 currentSeize_) {
        return _currentSeize;
    }

    /// @inheritdoc VM_IBondingSurfaceRestricted
    function getLiquidityVaultController()
        public
        view
        returns (address liquidityVaultController_)
    {
        return address(_liquidityVaultController);
    }

    /// @inheritdoc VM_IBondingSurfaceRestricted
    function getLastSeizeTimestamp()
        public
        view
        returns (uint lastSeizeTimestamp_)
    {
        return _lastSeizeTimestamp;
    }

    /// @inheritdoc VM_IBondingSurfaceRestricted
    function getTokenVault() public view returns (address tokenVault_) {
        return address(_tokenVault);
    }

    /// @inheritdoc VM_IBondingSurfaceRestricted
    function isBuyAndSellRestricted()
        public
        view
        returns (bool buyAndSellIsRestricted_)
    {
        return _buyAndSellIsRestricted;
    }

    /// @inheritdoc PR_IRepayer
    function getRepayableAmount()
        external
        view
        returns (uint repayableAmount_)
    {
        return _getRepayableAmount();
    }

    // ========================================================================
    // Public Mutating Functions

    // ------------------------------------------------------------------------
    // Mutating - Token Manipulation Functions

    /// @inheritdoc B_IBondingCurve
    /// @dev    The buy functionality can be restricted to the
    ///         CURVE_INTERACTION_ROLE.
    function buyFor(address receiver_, uint depositAmount_, uint minAmountOut_)
        public
        virtual
        override(B_BondingCurve, B_IBondingCurve)
        onlyIfNotBuyAndSellRestricted
    {
        super.buyFor(receiver_, depositAmount_, minAmountOut_);
    }

    /// @inheritdoc B_IBondingCurve
    /// @dev    The buy functionality can be restricted to the
    ///         CURVE_INTERACTION_ROLE.
    function buy(uint depositAmount_, uint minAmountOut_)
        public
        virtual
        override(B_BondingCurve, B_IBondingCurve)
    {
        buyFor(_msgSender(), depositAmount_, minAmountOut_);
    }

    /// @inheritdoc B_IBondingCurveRedemption
    /// @dev    The sell functionality can be restricted to the
    ///         CURVE_INTERACTION_ROLE.
    function sellTo(address receiver_, uint depositAmount_, uint minAmountOut_)
        public
        virtual
        override(B_BondingCurveRedemption, B_IBondingCurveRedemption)
        onlyIfNotBuyAndSellRestricted
    {
        super.sellTo(receiver_, depositAmount_, minAmountOut_);
    }

    /// @inheritdoc B_IBondingCurveRedemption
    /// @dev    The sell functionality can be restricted to the
    ///         CURVE_INTERACTION_ROLE.
    function sell(uint depositAmount_, uint minAmountOut_)
        public
        virtual
        override(B_BondingCurveRedemption, B_IBondingCurveRedemption)
    {
        sellTo(_msgSender(), depositAmount_, minAmountOut_);
    }

    /// @inheritdoc VM_IBondingSurfaceRestricted
    function burnIssuanceToken(uint amount_) external {
        _burn(_msgSender(), amount_);
    }

    /// @inheritdoc VM_IBondingSurfaceRestricted
    function burnIssuanceTokenFor(address owner_, uint amount_) external {
        if (owner_ != _msgSender()) {
            // Does not update allowance if set to infinite.
            _spendAllowance(owner_, _msgSender(), amount_);
        }
        // Will revert if balance < amount.
        _burn(owner_, amount_);
    }

    // ------------------------------------------------------------------------
    // Mutating - OnlyLiquidityVaultController Functions

    /// @inheritdoc PR_IRepayer
    function transferRepayment(address to_, uint amount_)
        external
        validReceiver(to_)
        onlyLiquidityVaultController
    {
        if (amount_ > _getRepayableAmount()) {
            revert Repayer__InsufficientCollateralForRepayerTransfer();
        }
        __Module_orchestrator.fundingManager().token()
            .safeTransfer(to_, amount_);
        if (MIN_RESERVE > token().balanceOf(address(this))) {
            revert VM_BondingSurfaceRedemption__MinReserveReached();
        }

        emit RepaymentTransfer(to_, amount_);
    }

    // ------------------------------------------------------------------------
    // Mutating - OnlyCoverManager Functions

    /// @inheritdoc VM_IBondingSurfaceRestricted
    function restrictBuyAndSell() external onlyModuleRole(COVER_MANAGER_ROLE) {
        _buyAndSellIsRestricted = true;
        emit BuyAndSellIsRestricted();
    }

    /// @inheritdoc VM_IBondingSurfaceRestricted
    function unrestrictBuyAndSell()
        external
        onlyModuleRole(COVER_MANAGER_ROLE)
    {
        _buyAndSellIsRestricted = false;
        emit BuyAndSellIsUnrestricted();
    }

    /// @inheritdoc VM_IBondingSurfaceRestricted
    function seize(uint amount_) public onlyModuleRole(COVER_MANAGER_ROLE) {
        uint seizableAmount = getSeizableAmount();
        if (amount_ > seizableAmount) {
            revert VM_BondingSurfaceRestricted__InvalidSeizeAmount(seizableAmount);
        }
        // solhint-disable-next-line not-rely-on-time
        else if (_lastSeizeTimestamp + SEIZE_DELAY > block.timestamp) {
            revert VM_BondingSurfaceRestricted__SeizeTimeout(_lastSeizeTimestamp
                    + SEIZE_DELAY);
        }

        uint capitalAvailable = _getCapitalAvailable();
        // The asset pool must never be empty.
        if (capitalAvailable - amount_ < MIN_RESERVE) {
            amount_ = capitalAvailable - MIN_RESERVE;
        }

        // solhint-disable-next-line not-rely-on-time
        _lastSeizeTimestamp = block.timestamp;
        _token.transfer(_msgSender(), amount_);
        emit CollateralSeized(amount_);
    }

    /// @inheritdoc VM_IBondingSurfaceRestricted
    function adjustSeize(uint64 seize_)
        public
        onlyModuleRole(COVER_MANAGER_ROLE)
    {
        _setSeize(seize_);
    }

    /// @inheritdoc VM_IBondingSurfaceRestricted
    function setLiquidityVaultControllerContract(address lvc_)
        external
        onlyModuleRole(COVER_MANAGER_ROLE)
    {
        if (address(lvc_) == address(0) || address(lvc_) == address(this)) {
            revert VM_BondingSurfaceRestricted__InvalidInputAddress();
        }
        emit LiquidityVaultControllerChanged(
            address(lvc_), address(_liquidityVaultController)
        );
        _liquidityVaultController = lvc_;
    }

    /// @inheritdoc PR_IRepayer
    function setRepayableAmount(uint amount_)
        external
        onlyModuleRole(COVER_MANAGER_ROLE)
    {
        if (amount_ > _getSmallerCaCr()) {
            revert VM_IBondingSurfaceRedemption.VM_BondingSurfaceRedemption__InvalidInputAmount();
        }
        emit RepayableAmountChanged(amount_, _repayableAmount);
        _repayableAmount = amount_;
    }

    // ------------------------------------------------------------------------
    // Mutating - B_BondingCurveRedemption Overrides

    /// @inheritdoc B_IBondingCurveRedemption
    function setSellFee(uint fee_)
        external
        virtual
        override(B_BondingCurveRedemption, B_IBondingCurveRedemption)
        onlyModuleRole(COVER_MANAGER_ROLE)
    {
        _setSellFee(fee_);
    }

    // ------------------------------------------------------------------------
    // Mutating - OnlyRiskManager Functions

    /// @inheritdoc VM_IBondingSurfaceRedemption
    function setCapitalRequired(uint newCapitalRequired_)
        public
        override(VM_BondingSurfaceRedemption, VM_IBondingSurfaceRedemption)
        onlyModuleRole(RISK_MANAGER_ROLE)
    {
        _setCapitalRequired(newCapitalRequired_);
    }

    /// @inheritdoc VM_IBondingSurfaceRedemption
    function setBasePriceMultiplier(uint newBasePriceMultiplier_)
        public
        override(VM_BondingSurfaceRedemption, VM_IBondingSurfaceRedemption)
        onlyModuleRole(RISK_MANAGER_ROLE)
    {
        _setBasePriceMultiplier(newBasePriceMultiplier_);
    }

    // ------------------------------------------------------------------------
    // Mutating - OnlyOrchestratorAdmin Functions

    /// @inheritdoc VM_IBondingSurfaceRestricted
    function setTokenVault(address tokenVault_) external onlyOrchestratorAdmin {
        _setTokenVault(tokenVault_);
    }

    /// @inheritdoc B_IBondingCurve
    function withdrawProjectCollateralFee(
        address, /* receiver_ */
        uint /* amount_ */
    )
        public
        view
        override(B_BondingCurve, B_IBondingCurve)
        onlyOrchestratorAdmin
    {
        revert VM_BondingSurfaceRestricted__InvalidFunctionality();
    }

    // ========================================================================
    // Internal Functions

    /// @notice Sets the token vault address.
    /// @param  tokenVault_ The address of the token vault.
    function _setTokenVault(address tokenVault_)
        internal
        validAddress(tokenVault_)
    {
        _tokenVault = tokenVault_;
        emit TokenVaultSet(tokenVault_);
    }

    /// @notice Set the current seize state, which defines the percentage
    ///         of seizable amount.
    /// @dev    Reverts if the seize is greater than the MAX_SEIZE.
    /// @param  seize_ The new seize value.
    function _setSeize(uint64 seize_) internal {
        if (seize_ > MAX_SEIZE) {
            revert VM_BondingSurfaceRestricted__InvalidSeize(seize_);
        }
        emit SeizeChanged(_currentSeize, seize_);
        _currentSeize = seize_;
    }

    /// @notice Returns the repayable amount.
    /// @dev    If the repayable amount was not defined, it is automatically set
    ///         to the smaller one between the Ca and the Cr value.
    /// @dev    The repayable amount as maximum is applied when it is greater
    ///         than 0 and is less than the smallest between Cr and Ca.
    /// @return repayableAmount_ The repayable amount.
    function _getRepayableAmount()
        internal
        view
        returns (uint repayableAmount_)
    {
        uint repayable = _getSmallerCaCr();
        return (_repayableAmount == 0 || _repayableAmount > repayable)
            ? repayable
            : _repayableAmount;
    }

    /// @notice Returns the smaller of the Capital Available (Ca) and Capital
    ///         Required (Cr).
    /// @dev    If the balance of the Capital Available (Ca) is larger than
    ///         the Capital Required (Cr), the repayable amount can be less
    ///         than or equal to Cr.
    /// @dev    If the Ca is lt Cr, the max repayable amount is the Ca.
    /// @return smallerCaCr_    The smaller of the Capital Available (Ca)
    ///                         and Capital Required (Cr).
    function _getSmallerCaCr() internal view returns (uint smallerCaCr_) {
        uint ca = _getCapitalAvailable();
        uint cr = _capitalRequired;
        return ca > cr ? cr : ca;
    }

    /// @notice Processes project fee by transfer.
    /// @param  workflowFeeAmount_ The amount of project fee to transfer.
    function _projectFeeCollected(uint workflowFeeAmount_) internal override {
        _token.safeTransfer(_tokenVault, workflowFeeAmount_);
        emit ProjectCollateralFeeWithdrawn(_tokenVault, workflowFeeAmount_);
    }

    // ------------------------------------------------------------------------
    // Internal - Modifier Functions

    /// @notice Ensures that only the Liquidity Vault Controller can call the
    ///         function.
    function _ensureOnlyLiquidityVaultController() internal view {
        if (_msgSender() != address(_liquidityVaultController)) {
            revert VM_BondingSurfaceRestricted__InvalidLiquidityVaultController(_msgSender());
        }
    }

    /// @notice Validate if buy and sell is restricted, and if so
    ///         check if the caller has the CURVE_INTERACTION_ROLE.
    function _onlyIfNotBuyAndSellRestrictedModifier() internal view {
        if (_buyAndSellIsRestricted) {
            _checkRoleModifier(
                __Module_orchestrator.authorizer()
                    .generateRoleId(address(this), CURVE_INTERACTION_ROLE),
                _msgSender()
            );
        }
    }

    // ------------------------------------------------------------------------
    // Internal - B_BondingCurve Overrides

    /// @notice Validates the project fee.
    /// @dev    Reverts if the project fee is greater than the maximum fee.
    /// @param  projectFee_ The project fee.
    function _validateProjectFee(uint projectFee_)
        internal
        pure
        override(B_BondingCurve)
    {
        if (projectFee_ > MAX_FEE) {
            revert Module__BondingCurveBase__InvalidFeePercentage();
        }
    }
}
