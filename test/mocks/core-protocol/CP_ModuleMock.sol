// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

import {
    CP_Module,
    CP_IModule,
    CP_IWorkflowCoordinator
} from "@cp/CP_Module.sol";

contract CP_ModuleMock is CP_Module {
    function init(
        CP_IWorkflowCoordinator orchestrator_,
        Metadata memory metadata,
        bytes memory
    ) public virtual override(CP_Module) initializer {
        __Module_init(orchestrator_, metadata);
    }

    // Note that the `initializer` modifier is missing.
    function initNoInitializer(
        CP_IWorkflowCoordinator orchestrator_,
        Metadata memory metadata,
        bytes memory
    ) external {
        __Module_init(orchestrator_, metadata);
    }

    function original_msgSender()
        external
        view
        virtual
        returns (address sender)
    {
        return _msgSender();
    }

    function original_msgData() external view virtual returns (bytes calldata) {
        return _msgData();
    }

    function original_getFeeManagerCollateralFeeData(bytes4 functionSelector)
        external
        view
        returns (uint, address)
    {
        return _getFeeManagerCollateralFeeData(functionSelector);
    }

    function original_getFeeManagerIssuanceFeeData(bytes4 functionSelector)
        external
        view
        returns (uint, address)
    {
        return _getFeeManagerIssuanceFeeData(functionSelector);
    }

    // Empty function used to test the modifier `onlyPaymentClient`
    function modifierOnlyPaymentClientCheck() external view onlyPaymentClient {}

    function modifierOnlyValidAddressCheck(address to)
        external
        view
        validAddress(to)
    {}
}
