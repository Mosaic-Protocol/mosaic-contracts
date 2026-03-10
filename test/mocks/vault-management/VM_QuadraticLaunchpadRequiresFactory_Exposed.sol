// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// Internal Dependencies
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";
import {
    VM_QuadraticLaunchpadRequiresFactory
} from "@vm/VM_QuadraticLaunchpadRequiresFactory.sol";
import {VM_QuadraticLaunchpad} from "@vm/VM_QuadraticLaunchpad.sol";

import {
    VM_IQuadraticLaunchpad
} from "@vm/interfaces/VM_IQuadraticLaunchpad.sol";

// SuT
import {
    VM_QuadraticLaunchpadRequiresFactory
} from "@vm/VM_QuadraticLaunchpadRequiresFactory.sol";
import {
    VM_IQuadraticLaunchpadRequiresFactory
} from "@vm/interfaces/VM_IQuadraticLaunchpadRequiresFactory.sol";
import {
    VM_IQuadraticLaunchpadRequiresFactory
} from "@vm/interfaces/VM_IQuadraticLaunchpadRequiresFactory.sol";
import {B_IQuadraticFormula} from "@base/interfaces/B_IQuadraticFormula.sol";
import {CP_Module} from "@cp/CP_Module.sol";

// External Interfaces
import {IERC20} from "@oz/token/ERC20/IERC20.sol";
import {IERC20Metadata} from "@oz/token/ERC20/extensions/IERC20Metadata.sol";
import {
    ERC165Upgradeable
} from "@oz-up/utils/introspection/ERC165Upgradeable.sol";

contract VM_QuadraticLaunchpadRequiresFactory_Exposed is
    VM_QuadraticLaunchpadRequiresFactory
{
    // -------------------------------------------------------------------------
    // The VM_QuadraticLaunchpadRequiresFactory is not abstract, so all the necessary functions are already implemented
    // The goal of this mock is to provide direct access to internal functions for testing purposes.

    // Internal variables for testing (since parent variables are private)
    uint internal _threshold;
    address internal _vault;
    address internal _feeVault;
    IERC20 internal _token;
    uint internal _maxIssuanceSupply;
    bool internal _launchpadFactoryConfirmation;
    uint internal _vaultAllocationBps;

    // -------------------------------------------------------------------------
    // Override Functions

    // Override the onlyLaunchpadFactory modifier for testing
    function init(
        CP_IWorkflowCoordinator orchestrator_,
        Metadata memory metadata,
        bytes memory configData
    ) external virtual override initializer {
        // Skip the onlyLaunchpadFactory modifier for testing
        __Module_init(orchestrator_, metadata);

        (
            address issuanceToken,
            address acceptedToken,
            address feeVault,
            uint threshold,
            uint maxIssuanceSupply,
            uint vaultAllocationBps,
            BondingCurveProperties memory bondingCurveProperties,
            address vault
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

        _threshold = threshold;
        _vault = vault;
        _feeVault = feeVault;
        _maxIssuanceSupply = maxIssuanceSupply;
        _vaultAllocationBps = vaultAllocationBps;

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
    // Mock access for internal functions

    function call_token() external view returns (IERC20) {
        // Override token function to return the token from this contract, instead of the parent contract, because the parent contract has an internal setter
        return _token;
    }

    function call_BPS() external pure returns (uint) {
        return BPS;
    }

    function call_PPM() external pure returns (uint32) {
        return PPM;
    }

    function call_reserveRatioForBuying() external view returns (uint32) {
        return reserveRatioForBuying;
    }

    function call_reserveRatioForSelling() external view returns (uint32) {
        return reserveRatioForSelling;
    }

    function call_collateralTokenDecimals() external view returns (uint8) {
        return collateralTokenDecimals;
    }

    function call_issuanceTokenDecimals() external view returns (uint8) {
        return issuanceTokenDecimals;
    }

    function call_virtualIssuanceSupply() external view returns (uint) {
        return virtualIssuanceSupply;
    }

    function call_virtualCollateralSupply() external view returns (uint) {
        return virtualCollateralSupply;
    }

    function call_threshold() external view returns (uint) {
        return _threshold;
    }

    function call_vault() external view returns (address) {
        return _vault;
    }

    function call_vaultAllocationBps() external view returns (uint) {
        return _vaultAllocationBps;
    }

    // Expose internal functions for testing
    function exposed_thresholdReached() external {
        _thresholdReached();
    }

    function exposed_createPool(
        uint collateralAmount,
        uint issuanceAmount,
        uint160 sqrtPriceX96
    ) external {
        _createPool(collateralAmount, issuanceAmount, sqrtPriceX96);
    }

    function exposed_calculateSqrtPriceX96(uint price)
        external
        pure
        returns (uint160)
    {
        return _calculateSqrtPriceX96(price);
    }

    // Helper functions for testing
    function setThreshold(uint newThreshold) external {
        _threshold = newThreshold;
    }

    // Override mint function for testing
    function _mint(address to, uint amount) internal override {
        // Call the parent implementation
        super._mint(to, amount);
    }

    // Expose the calcAmountsForUniswapV3PoolCreation function for testing
    function exposed_calcAmountsForPoolCreation()
        external
        view
        returns (uint collateralAmount, uint issuanceAmount)
    {
        return _calcAmountsForPoolCreation();
    }

    // Helper function to set max issuance supply for testing
    function setMaxIssuanceSupply(uint newMaxSupply) external {
        _maxIssuanceSupply = newMaxSupply;
    }

    // Expose launchpad factory confirmation for testing
    function exposed_launchpadFactoryConfirmation()
        external
        view
        returns (bool)
    {
        return _launchpadFactoryConfirmation;
    }

    // Helper function to set launchpad factory confirmation for testing
    function setLaunchpadFactoryConfirmation(bool confirmed) external {
        _launchpadFactoryConfirmation = confirmed;
    }

    // Helper functions for testing project fees
    function setProjectCollateralFeeCollected(uint amount) external {
        projectCollateralFeeCollected = amount;
    }

    function getProjectCollateralFeeCollected() external view returns (uint) {
        return projectCollateralFeeCollected;
    }

    // Expose the init function for testing with feeVault parameter
    function exposed_init(
        CP_IWorkflowCoordinator orchestrator_,
        Metadata memory metadata,
        bytes memory configData
    ) external {
        __Module_init(orchestrator_, metadata);

        (
            address issuanceToken,
            address acceptedToken,
            address vault,
            address feeVault,
            uint threshold,
            uint maxIssuanceSupply,
            uint vaultAllocationBps,
            BondingCurveProperties memory bondingCurveProperties,
            address positionManager
        ) = abi.decode(
            configData,
            (
                address,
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

        // Use the parent contract's variables (they are accessible via inheritance)
        // We'll just set our local variables for testing purposes
        _vault = vault;
        _feeVault = feeVault;
        _threshold = threshold;
        _maxIssuanceSupply = maxIssuanceSupply;

        if (feeVault == address(0)) {
            revert VM_IQuadraticLaunchpad.FM_BC_Bancor_Launchpad__InvalidFeeVault();
        }
    }
}
