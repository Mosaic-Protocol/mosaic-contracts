// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// Internal Interfaces
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";
import {CP_IModule} from "@cp/interfaces/CP_IModule.sol";
import {
    VM_IQuadraticLaunchpadRequiresFactory
} from "./interfaces/VM_IQuadraticLaunchpadRequiresFactory.sol";

// Internal Dependencies
import {
    VM_QuadraticVirtualSupplyRedemption
} from "@vm/VM_QuadraticVirtualSupplyRedemption.sol";
import {VM_QuadraticLaunchpad} from "@vm/VM_QuadraticLaunchpad.sol";
import {VM_FactoryAddressHolder} from "@vm/VM_FactoryAddressHolder.sol";

// External Interfaces
import {IERC20} from "@oz/token/ERC20/IERC20.sol";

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
 *          reached, 50% of the balance is transferred to a vault and the remaining
 *          50% is used to create a Pool with issuance tokens.
 *
 * @custom:security-contact security@mosaic.build
 *                          In case of any concerns or findings, please refer to our Security Policy
 *                          at mosaic.build/security or email us directly!
 *
 * @author  Mosaic
 */
contract VM_QuadraticLaunchpadRequiresFactory is
    VM_IQuadraticLaunchpadRequiresFactory,
    VM_QuadraticLaunchpad,
    VM_FactoryAddressHolder
{
    using SafeERC20 for IERC20;

    /// @inheritdoc VM_QuadraticLaunchpad
    function supportsInterface(bytes4 interfaceId)
        public
        view
        virtual
        override(VM_QuadraticLaunchpad)
        returns (bool supportsInterface_)
    {
        return interfaceId
                == type(VM_IQuadraticLaunchpadRequiresFactory).interfaceId
            || super.supportsInterface(interfaceId);
    }

    //--------------------------------------------------------------------------
    // Storage

    /// @dev    Confirmation flag for the Launchpad BC Factory
    bool private _launchpadFactoryConfirmation = false;

    //--------------------------------------------------------------------------
    // Initializer

    function init(
        CP_IWorkflowCoordinator orchestrator_,
        CP_IModule.Metadata memory metadata,
        bytes memory configData
    ) external virtual override initializer {
        __VM_QuadraticLaunchpad_Init(orchestrator_, metadata, configData);
    }

    //--------------------------------------------------------------------------
    // Modifiers

    /// @dev    Modifier to ensure the caller is the Launchpad BC Factory.
    modifier onlyLaunchpadFactory() {
        _requireFactoryAddress();
        _;
    }

    modifier launchpadFactoryConfirmed() {
        _requireFactoryConfirmation();
        _;
    }

    //--------------------------------------------------------------------------
    // Public Functions

    function confirmAsLaunchpadFactory() external onlyLaunchpadFactory {
        _launchpadFactoryConfirmation = true;
        emit LaunchpadFactoryConfirmed(_msgSender());
    }

    /// @inheritdoc VM_QuadraticVirtualSupplyRedemption
    function buyFor(address _receiver, uint _depositAmount, uint _minAmountOut)
        public
        override(VM_QuadraticLaunchpad)
        launchpadFactoryConfirmed
    {
        super.buyFor(_receiver, _depositAmount, _minAmountOut);
    }

    //--------------------------------------------------------------------------
    // Internal Functions

    function _requireFactoryConfirmation() internal view {
        if (!_launchpadFactoryConfirmation) {
            revert FM_BC_Bancor_Launchpad__NotEnabled();
        }
    }

    function _requireFactoryAddress() internal view {
        if (msg.sender != FACTORY_ADDRESS) {
            revert FM_BC_Bancor_Launchpad__InvalidSender();
        }
    }
}
