// SPDX-License-Identifier: GPL-3.0-or-later
pragma solidity ^0.8.24;

import "forge-std/console.sol";

// Internal Dependencies
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";

// SuT
import {
    B_BondingCurveRedemption,
    B_IBondingCurveRedemption
} from "@base/B_BondingCurveRedemption.sol";
import {B_BondingCurve, B_IBondingCurve} from "@base/B_BondingCurve.sol";

import {B_IQuadraticFormula} from "@base/interfaces/B_IQuadraticFormula.sol";
import {CP_Module} from "@cp/CP_Module.sol";
import {VM_IVaultManager} from "@vm/interfaces/VM_IVaultManager.sol";
// External Interfaces
import {IERC20} from "@oz/token/ERC20/IERC20.sol";

contract B_BondingCurveRedemptionMock is B_BondingCurveRedemption {
    B_IQuadraticFormula public formula;

    // -------------------------------------------------------------------------
    // Override Functions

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
            bool _buyIsOpen,
            bool _sellIsOpen
        ) = abi.decode(configData, (address, address, uint, bool, bool));

        _setIssuanceToken(_issuanceToken);

        formula = B_IQuadraticFormula(_formula);

        _setBuyFee(_buyFee);

        buyIsOpen = _buyIsOpen;

        sellIsOpen = _sellIsOpen;
    }

    function _issueTokensFormulaWrapper(uint _depositAmount)
        internal
        pure
        override
        returns (uint)
    {
        // Since this is a mock, we will always mint the same amount of tokens as have been deposited
        // Integration tests using the actual Formula can be found in the B_QuadraticFormulaFundingManagerTest.t.sol
        return _depositAmount;
    }

    function _redeemTokensFormulaWrapper(uint _depositAmount)
        internal
        pure
        override(B_BondingCurveRedemption)
        returns (uint)
    {
        // Since this is a mock, we will always redeem the same amount of tokens as have been deposited
        // Integration tests using the actual Formula can be found in the B_QuadraticFormulaFundingManagerTest.t.sol
        return _depositAmount;
    }

    uint public distributeIssuanceTokenFunctionCalled;

    function _handleIssuanceTokensAfterBuy(
        address _receiver,
        uint _issuanceTokenAmount
    ) internal virtual override {
        _mint(_receiver, _issuanceTokenAmount);
        distributeIssuanceTokenFunctionCalled++;
    }

    uint public distributeCollateralTokenAfterSellFunctionCalled;

    function _handleCollateralTokensAfterSell(address, uint)
        internal
        virtual
        override
    {
        distributeCollateralTokenAfterSellFunctionCalled++;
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

    function getStaticPriceForSelling()
        external
        view
        override(B_BondingCurveRedemption)
        returns (uint)
    {}

    function getStaticPriceForBuying()
        external
        view
        override(B_BondingCurve, B_IBondingCurve)
        returns (uint)
    {}

    // -------------------------------------------------------------------------
    // Mock access for internal functions

    function call_BPS() external pure returns (uint) {
        return BPS;
    }

    function call_sellOrder(
        address _receiver,
        uint _depositAmount,
        uint _minAmountOut
    )
        external
        returns (uint totalCollateralTokenMovedOut, uint issuanceFeeAmount)
    {
        return _sellOrder(_receiver, _depositAmount, _minAmountOut);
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
}
