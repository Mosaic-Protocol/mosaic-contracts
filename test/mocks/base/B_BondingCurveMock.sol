// SPDX-License-Identifier: GPL-3.0-or-later
pragma solidity ^0.8.24;

import "forge-std/console.sol";

// Internal Dependencies
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";

// SuT
import {B_BondingCurve, B_IBondingCurve} from "@base/B_BondingCurve.sol";
import {B_IQuadraticFormula} from "@base/interfaces/B_IQuadraticFormula.sol";
import {CP_Module} from "@cp/CP_Module.sol";
import {VM_IVaultManager} from "@vm/interfaces/VM_IVaultManager.sol";
// External Interfaces
import {IERC20} from "@oz/token/ERC20/IERC20.sol";

contract B_BondingCurveMock is B_BondingCurve {
    B_IQuadraticFormula public formula;

    function init(
        CP_IWorkflowCoordinator orchestrator_,
        Metadata memory metadata,
        bytes memory configData
    ) external override(CP_Module) initializer {
        __Module_init(orchestrator_, metadata);

        (
            address _issuanceToken,
            address _formula,
            uint _buyFee,
            bool _buyIsOpen
        ) = abi.decode(configData, (address, address, uint, bool));

        _setIssuanceToken(address(_issuanceToken));

        formula = B_IQuadraticFormula(_formula);

        _setBuyFee(_buyFee);

        buyIsOpen = _buyIsOpen;
    }

    function _issueTokensFormulaWrapper(uint _depositAmount)
        internal
        pure
        override(B_BondingCurve)
        returns (uint)
    {
        // Since this is a mock, we will always mint the same amount of tokens as have been deposited
        // Integration tests using the actual Formula can be found in the B_QuadraticFormulaFundingManagerTest.t.sol
        return _depositAmount;
    }

    function getStaticPriceForBuying()
        external
        view
        override(B_BondingCurve)
        returns (uint)
    {}

    // -------------------------------------------------------------------------
    // Override Functions

    uint public distributeIssuanceTokenFunctionCalled;

    function _handleIssuanceTokensAfterBuy(
        address, /*_receiver*/
        uint /*_amount*/
    )
        internal
        virtual
        override
    {
        distributeIssuanceTokenFunctionCalled++;
    }

    uint public processCollateralTokensForBuyOperationFunctionCalled;

    function _processCollateralTokensForBuyOperation(
        uint /*_amount*/
    )
        internal
        virtual
        override
    {
        processCollateralTokensForBuyOperationFunctionCalled++;
    }

    // -------------------------------------------------------------------------
    // Mock access for internal functions

    function call_calculatePurchaseReturn(uint _depositAmount)
        external
        view
        returns (uint)
    {
        return calculatePurchaseReturn(_depositAmount);
    }

    function call_withdrawProjectCollateralFee(address _receiver, uint _amount)
        public
    {
        withdrawProjectCollateralFee(_receiver, _amount);
    }

    function call_BPS() external pure returns (uint) {
        return BPS;
    }

    function call_buyOrder(
        address _receiver,
        uint _depositAmount,
        uint _minAmountOut
    )
        external
        returns (uint totalIssuanceTokenMinted, uint collateralFeeAmount)
    {
        return _buyOrder(_receiver, _depositAmount, _minAmountOut);
    }

    function call_processProtocolFeeViaTransfer(
        address _treasury,
        IERC20 _token,
        uint _feeAmount
    ) external {
        _processProtocolFeeViaTransfer(_treasury, _token, _feeAmount);
    }

    function call_processProtocolFeeViaMinting(
        address _treasury,
        uint _feeAmount
    ) external {
        _processProtocolFeeViaMinting(_treasury, _feeAmount);
    }

    function call_getBuyFeesAndTreasuryAddresses()
        external
        view
        returns (
            address collateralTreasury,
            address issuanceTreasury,
            uint collateralBuyFeePercentage,
            uint issuanceBuyFeePercentage
        )
    {
        return _getFunctionFeesAndTreasuryAddresses(
            bytes4(keccak256(bytes("_buyOrder(address,uint,uint)")))
        );
    }

    function call_calculateNetAndSplitFees(
        uint _totalAmount,
        uint _protocolFee,
        uint _workflowFee
    )
        external
        pure
        returns (uint netAmount, uint protocolFeeAmount, uint workflowFeeAmount)
    {
        return
            _calculateNetAndSplitFees(_totalAmount, _protocolFee, _workflowFee);
    }

    // Since the init calls are not registered for coverage, we call expose setIssuanceToken to get to 100% test coverage.
    function call_setIssuanceToken(address _newIssuanceToken) external {
        _setIssuanceToken(_newIssuanceToken);
    }

    function exposed_projectFeeCollected(uint _workflowFeeAmount) external {
        _projectFeeCollected(_workflowFeeAmount);
    }

    // Returns the internal variable of the issuance token storage
    function exposed_issuanceToken() external view returns (address) {
        return address(issuanceToken);
    }
    // -------------------------------------------------------------------------
    // Helper function

    function setProjectCollateralFeeCollectedHelper(uint _amount) external {
        projectCollateralFeeCollected = _amount;
    }

    function call_ensureNonZeroTradeParameters(
        uint _depositAmount,
        uint _minAmountOut
    ) external pure {
        _ensureNonZeroTradeParameters(_depositAmount, _minAmountOut);
    }
}
