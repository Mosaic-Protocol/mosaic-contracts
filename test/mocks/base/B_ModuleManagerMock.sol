// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// Internal Dependencies
import {B_ModuleManager, B_IModuleManager} from "@base/B_ModuleManager.sol";

contract B_ModuleManagerMock is B_ModuleManager {
    mapping(address => bool) private _authorized;

    bool private _allAuthorized;
    bool private _registeredProxyCheckShouldFail;

    constructor(address _trustedForwarder) B_ModuleManager(_trustedForwarder) {}

    function __ModuleManager_setIsAuthorized(address who, bool to) external {
        _authorized[who] = to;
    }

    function __ModuleManager_setAllAuthorized(bool to) external {
        _allAuthorized = to;
    }

    function __ModuleManager_setRegisteredProxyCheckShouldFail(bool to)
        external
    {
        _registeredProxyCheckShouldFail = to;
    }

    function init(
        address,
        /*moduleManager*/
        address[] calldata modules
    )
        external
        initializer
    {
        __ModuleManager_init(address(this), modules);
    }

    // Note that the `initializer` modifier is missing.
    function initNoInitializer(
        address, /*moduleManager*/
        address[] calldata modules
    )
        external
    {
        __ModuleManager_init(address(this), modules);
    }

    function unmockedInit(address moduleManager, address[] calldata modules)
        external
        initializer
    {
        __ModuleManager_init(moduleManager, modules);
    }

    function getOrchestratorOfProxy(
        address /*proxy*/
    )
        external
        view
        returns (address)
    {
        return _registeredProxyCheckShouldFail ? address(0) : address(this);
    }

    function call_cancelModuleUpdate(address module) external {
        _cancelModuleUpdate(module);
    }

    function call_initiateAddModuleWithTimelock(address module) external {
        _initiateAddModuleWithTimelock(module);
    }

    function call_initiateRemoveModuleWithTimelock(address module) external {
        _initiateRemoveModuleWithTimelock(module);
    }

    function call_executeAddModule(address module) external {
        _executeAddModule(module);
    }

    function call_executeRemoveModule(address module) external {
        _executeRemoveModule(module);
    }

    function __ModuleManager_isAuthorized(address who)
        internal
        view
        override(B_ModuleManager)
        returns (bool)
    {
        return _authorized[who] || _allAuthorized;
    }
}
