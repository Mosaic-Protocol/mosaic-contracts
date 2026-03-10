// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// Internal Dependencies
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";
import {VM_QuadraticLaunchpad} from "@vm/VM_QuadraticLaunchpad.sol";
import {
    VM_IQuadraticLaunchpad
} from "@vm/interfaces/VM_IQuadraticLaunchpad.sol";
import {B_IQuadraticFormula} from "@base/interfaces/B_IQuadraticFormula.sol";
import {CP_Module} from "@cp/CP_Module.sol";
import {CP_IModule} from "@cp/interfaces/CP_IModule.sol";
import {PR_IPoolCreator} from "@pr/interfaces/PR_IPoolCreator.sol";

// External Interfaces
import {IERC20} from "@oz/token/ERC20/IERC20.sol";
import {IERC20Metadata} from "@oz/token/ERC20/extensions/IERC20Metadata.sol";
import {
    ERC165Upgradeable
} from "@oz-up/utils/introspection/ERC165Upgradeable.sol";

/**
 * @title   VM_QuadraticLaunchpad_Exposed
 * @notice  Exposed version of VM_QuadraticLaunchpad for testing internal functions
 */
contract VM_QuadraticLaunchpad_Exposed is VM_QuadraticLaunchpad {
    // -------------------------------------------------------------------------
    // Exposed Functions

    /// @notice Expose the thresholdReached internal function
    function exposed_thresholdReached() external {
        _thresholdReached();
    }

    /// @notice Expose the _createPool internal function
    function exposed_createPool(
        uint collateralAmount,
        uint issuanceAmount,
        uint160 sqrtPriceX96
    ) external {
        _createPool(collateralAmount, issuanceAmount, sqrtPriceX96);
    }

    /// @notice Expose the _calculateSqrtPriceX96 internal function
    function exposed_calculateSqrtPriceX96(uint price)
        external
        pure
        returns (uint160)
    {
        return _calculateSqrtPriceX96(price);
    }

    /// @notice Expose the _calcAmountsForPoolCreation internal function
    function exposed_calcAmountsForPoolCreation()
        external
        view
        returns (uint collateralAmount, uint issuanceAmount)
    {
        return _calcAmountsForPoolCreation();
    }

    // -------------------------------------------------------------------------
    // Helper Functions for Testing

    /// @notice Set the threshold for testing
    function setThreshold(uint newThreshold) external {
        threshold = newThreshold;
    }

    /// @notice Set the fee vault address for testing
    function setFeeVault(address newFeeVault) external {
        feeVault = newFeeVault;
    }

    /// @notice Set the pool creator for testing
    function setPoolCreator(address newPoolCreator) external {
        poolCreator = PR_IPoolCreator(newPoolCreator);
    }

    /// @notice Set project collateral fee collected for testing
    function setProjectCollateralFeeCollected(uint amount) external {
        projectCollateralFeeCollected = amount;
    }

    /// @notice Get project collateral fee collected for testing
    function getProjectCollateralFeeCollected() external view returns (uint) {
        return projectCollateralFeeCollected;
    }

    /// @notice Set buy/sell open status for testing
    function setBuyIsOpen(bool isOpen) external {
        buyIsOpen = isOpen;
    }

    function setSellIsOpen(bool isOpen) external {
        sellIsOpen = isOpen;
    }

    /// @notice Get the Q96 constant for testing
    function getQ96() external pure returns (uint) {
        return Q96;
    }
}

