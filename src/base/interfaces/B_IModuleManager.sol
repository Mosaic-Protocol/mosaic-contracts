// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// External Interfaces
import {CP_IERC2771Context} from "@cp/interfaces/CP_IERC2771Context.sol";

interface B_IModuleManager is CP_IERC2771Context {
    //--------------------------------------------------------------------------
    // Structs

    /// @notice The timelock struct to keep track of updating the registered modules.
    /// @param  timelockActive Is the timelock currently active.
    /// @param  timelockUntil Timestamp that represents from when the update can be carried out.
    struct ModuleUpdateTimelock {
        bool timelockActive;
        uint timelockUntil;
    }

    //--------------------------------------------------------------------------
    // Errors

    /// @notice Function is only callable by authorized address.
    error B_ModuleManager__CallerNotAuthorized();

    /// @notice Function is only callable by modules.
    error B_ModuleManager__OnlyCallableByModule();

    /// @notice Given module address invalid.
    error B_ModuleManager__InvalidModuleAddress();

    /// @notice Given address is a module.
    error B_ModuleManager__IsModule();

    /// @notice Given address is not a module.
    error B_ModuleManager__IsNotModule();

    /// @notice The {B_ModuleManager} has reached the maximum amount of modules.
    error B_ModuleManager__ModuleAmountOverLimits();

    /// @notice Timelock still active for the given module address.
    /// @param  _module The module address.
    /// @param  _timelockUntil The unix timestamp until the timelock is active.
    error B_ModuleManager__ModuleUpdateTimelockStillActive(
        address _module, uint _timelockUntil
    );

    /// @notice Module update is already in progress.
    error B_ModuleManager__ModuleUpdateAlreadyStarted();

    /// @notice Module has not been registered in our factory.
    error B_ModuleManager__ModuleNotRegistered();

    /// @notice Referenced {CP_ModuleFactory} is invalid.
    error B_ModuleManager__ModuleFactoryInvalid();

    //--------------------------------------------------------------------------
    // Events

    /// @notice Event emitted when module added.
    /// @param  module The module's address.
    event ModuleAdded(address indexed module);

    /// @notice Event emitted when module removed.
    /// @param  module The module's address.
    event ModuleRemoved(address indexed module);

    /// @notice Event emitted when updating a module is initiated, and the timelock starts;.
    /// @param  module The module's address.
    /// @param  timelockUntil The unix timestamp until the timelock is active.
    event ModuleTimelockStarted(address module, uint timelockUntil);

    /// @notice Event emitted when a module update is canceled.
    /// @param  module The module's address.
    event ModuleUpdateCanceled(address module);

    //--------------------------------------------------------------------------
    // Functions

    /// @notice Returns whether the address `module` is added as module.
    /// @param  module The module to check.
    /// @return True if module added, false otherwise.
    function isModule(address module) external view returns (bool);

    /// @notice Returns the list of all modules.
    /// @return List of all modules.
    function listModules() external view returns (address[] memory);

    /// @notice Returns the number of modules.
    /// @return The number of modules.
    function modulesSize() external view returns (uint8);

    //--------------------------------------------------------------------------
    // ERC2771 Context Upgradeable
    // @dev We imitate here the EIP2771 Standard to enable metatransactions

    /// @notice Returns wether the given address is the trusted forwarder or not.
    /// @dev	Exposes the ERC2771 isTrusted Forwarder.
    /// @param  forwarder The address to check.
    /// @return True if the address is the trusted forwarder, false otherwise.
    function isTrustedForwarder(address forwarder) external view returns (bool);

    /// @notice Returns the trusted forwarder for metatransactions.
    /// @dev	Exposes the ERC2771 isTrusted Forwarder.
    /// @return The trusted forwarder address.
    function trustedForwarder() external view returns (address);
}
