// SPDX-License-Identifier: GPL-3.0-or-later
pragma solidity ^0.8.24;

// Internal Dependencies
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";

// SuT
import {
    VM_BondingSurfaceRestricted,
    VM_IBondingSurfaceRestricted
} from "@vm/VM_BondingSurfaceRestricted.sol";
import {CP_Module} from "@cp/CP_Module.sol";

contract VM_BondingSurfaceRestricted_Exposed is VM_BondingSurfaceRestricted {
    // -------------------------------------------------------------------------
    // The goal of this mock is to provide direct access to internal functions for testing purposes.

    // -------------------------------------------------------------------------
    // Mock access for modifiers

    function exposed_onlyLiquidityVaultControllerModifier()
        external
        onlyLiquidityVaultController
    {}

    // -------------------------------------------------------------------------
    // Mock access for internal functions

    function exposed_onlyIfNotBuyAndSellRestrictedModifier() external view {
        _onlyIfNotBuyAndSellRestrictedModifier();
    }

    function exposed_getRepayableAmount()
        external
        view
        returns (uint repayableAmount_)
    {
        return _getRepayableAmount();
    }

    function exposed_getCapitalAvailable()
        external
        view
        returns (uint capitalAvailable_)
    {
        return _getCapitalAvailable();
    }

    function exposed_setSeize(uint64 seize_) external {
        _setSeize(seize_);
    }

    function exposed_setTokenVault(address tokenVault_) external {
        _setTokenVault(tokenVault_);
    }

    function exposed_getSmallerCaCr()
        external
        view
        returns (uint smallerCaCr_)
    {
        return _getSmallerCaCr();
    }

    function exposed_mint(address account_, uint amount_) external {
        _mint(account_, amount_);
    }

    function exposed_projectCollateralFeeCollected(uint amount_)
        external
        returns (uint projectCollateralFeeCollected_)
    {
        return projectCollateralFeeCollected = amount_;
    }

    function exposed_projectFeeCollected(uint workflowFeeAmount_) external {
        _projectFeeCollected(workflowFeeAmount_);
    }
}
