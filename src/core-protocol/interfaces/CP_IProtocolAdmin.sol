// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// Internal Dependencies
import {CP_IModule} from "@cp/interfaces/CP_IModule.sol";
import {CP_IModuleFactory} from "@cp/interfaces/CP_IModuleFactory.sol";

import {CP_IBeacon} from "@cp/interfaces/CP_IBeacon.sol";

/**
 * @title   Mosaic Protocol Governance Interface
 *
 * @notice  Central governance system that controls critical protocol operations including:
 *          - Module upgrades with timelock protection
 *          - Protocol fee management and configuration
 *          - Module registration and metadata management
 *          - Emergency shutdown and recovery procedures
 *          - Access control through community and team multisigs
 *
 * @dev     This interface defines the governance functions that allow the protocol to:
 *          - Evolve safely through controlled upgrades
 *          - Adapt fees and economic parameters
 *          - Add new modules and functionality
 *          - Respond to emergencies and security threats
 *          - Maintain decentralized control over protocol parameters
 */
interface CP_IProtocolAdmin {
    //--------------------------------------------------------------------------
    // Structs

    /// @notice Struct used to store information about a timelock for a {CP_IBeacon} upgrade.
    /// @dev	The timelock is needed to upgrade a {CP_IBeacon} to new implementation.
    /// @param  timelockActive Is the timelock currently active.
    /// @param  timelockUntilTimestamp that represents from when the upgrade can be carried out.
    /// @param  intendedImplementation The new inteded Implementation address of the {CP_IBeacon}.
    /// @param  intendedMinorVersion The new intended minor version of the {CP_IBeacon}.
    /// @param  intendedPatchVersion The new intended patch version of the {CP_IBeacon}.
    struct Timelock {
        bool timelockActive;
        uint timelockUntil;
        address intendedImplementation;
        uint intendedMinorVersion;
        uint intendedPatchVersion;
    }

    //--------------------------------------------------------------------------
    // Errors

    /// @notice This function can only be accessed by the linked {CP_ModuleFactory}.
    error Governor__OnlyLinkedModuleFactory();

    /// @notice This function can only be called when the linked {CP_IBeacon} array is empty.
    error Governor__LinkedBeaconsNotEmpty();

    /// @notice The given address is invalid.
    error Governor__InvalidAddress(address adr);

    /// @notice The given amount is invalid.
    error Governor__InvalidTimelockPeriod(uint amt);

    /// @notice The given target address is not accessible.
    error Governor__BeaconNotAccessible(address target);

    /// @notice This function can only be accessed by the CommunityMultisig or TeamMultisig.
    error Governor__OnlyCommunityOrTeamMultisig();

    /// @notice The timelock period needed for the {CP_IBeacon} to be upgraded has not been exceeded yet.
    error Governor__TimelockPeriodNotExceeded();

    /// @notice This upgrade process for this {CP_IBeacon} has not yet been started.
    error Governor__UpgradeProcessNotStarted();

    /// @notice The call to the target contract has failed.
    error Governor__CallToTargetContractFailed();

    //--------------------------------------------------------------------------
    // Events

    /// @notice Event emitted when a new beacon is added to the linked beacons.
    /// @param  beacon The address of the new beacon.
    event BeaconAddedToLinkedBeacons(address beacon);

    /// @notice Event emitted when a new timelock period for a upgrade of a {CP_IBeacon} is started.
    /// @param  beacon The address of the {CP_IBeacon}.
    /// @param  newImplementation The address of the new Implementation.
    /// @param  newMinorVersion The new minor version.
    /// @param  newPatchVersion The new patch version.
    /// @param  timelockExceeded Timestamp of when the timelock is exceeded.
    event BeaconTimelockStarted(
        address beacon,
        address newImplementation,
        uint newMinorVersion,
        uint newPatchVersion,
        uint timelockExceeded
    );

    /// @notice Event emitted when a {CP_IBeacon} is upgraded.
    /// @param  beacon The address of the {CP_IBeacon}.
    /// @param  newImplementation The address of the new Implementation.
    /// @param  newMinorVersion The new minor version.
    /// @param  newPatchVersion The new patch version.
    event BeaconUpgraded(
        address beacon,
        address newImplementation,
        uint newMinorVersion,
        uint newPatchVersion
    );

    /// @notice Event emitted when a {CP_IBeacon} upgraded is canceled.
    /// @param  beacon The address of the {CP_IBeacon}.
    event BeaconUpgradedCanceled(address beacon);

    /// @notice Event emitted when the fee manager is updated.
    /// @param  feeManager The address of the fee manager.
    event FeeManagerUpdated(address feeManager);

    /// @notice Event emitted when the module factory is updated.
    /// @param  moduleFactory The address of the module factory.
    event ModuleFactoryUpdated(address moduleFactory);

    /// @notice Event emitted when a timelock period is set.
    /// @param  newTimelockPeriod The new timelock period.
    event TimelockPeriodSet(uint newTimelockPeriod);

    /// @notice Event emitted when a {CP_IBeacon} shutdown is initiated.
    /// @param  beacon The address of the {CP_IBeacon}.
    event BeaconShutdownInitiated(address beacon);

    /// @notice Event emitted when a {CP_IBeacon} is forcefully upgraded and the implementation gets restarted immediatly.
    /// @param  beacon The address of the {CP_IBeacon}.
    /// @param  newImplementation The address of the new Implementation.
    /// @param  newMinorVersion The new minor version.
    /// @param  newPatchVersion The new patch version.
    event BeaconForcefullyUpgradedAndImplementationRestarted(
        address beacon,
        address newImplementation,
        uint newMinorVersion,
        uint newPatchVersion
    );

    /// @notice Event emitted when a {CP_IBeacon} implementation is restarted.
    /// @param  beacon The address of the {CP_IBeacon}.
    event BeaconImplementationRestarted(address beacon);

    /// @notice Event emitted when a the governor contract accepts the ownership over another contract.
    /// @param  adr The address of the contract that distributed the ownership.
    event OwnershipAccepted(address adr);

    //--------------------------------------------------------------------------
    // Initialization

    /// @notice The module's initializer function.
    /// @param  _communityMultisig The address of the community multisig.
    /// @param  _teamMultisig The address of the team multisig.
    /// @param  _timelockPeriod The timelock period needed to upgrade a {CP_IBeacon}.
    /// @param  _feeManager The address of the initial {CP_FeeRegistry}.
    /// @param  _moduleFactory The address of the initial {CP_ModuleFactory}.
    function init(
        address _communityMultisig,
        address _teamMultisig,
        uint _timelockPeriod,
        address _feeManager,
        address _moduleFactory
    ) external;

    /// @notice Callback function that is called by {CP_ModuleFactory} during initialization.
    /// @param  registeredBeacons The array of {CP_IBeacon}s that will be registered.
    function moduleFactoryInitCallback(CP_IBeacon[] calldata registeredBeacons)
        external;

    //--------------------------------------------------------------------------
    // Getter Functions

    /// @notice Returns the current timelock of a {CP_IBeacon} address.
    /// @param  beacon The address of the {CP_IBeacon}.
    /// @return The timelock of the {CP_IBeacon} address.
    function getBeaconTimelock(address beacon)
        external
        view
        returns (Timelock memory);

    /// @notice Returns the list of currently linked {CP_IBeacon}s.
    /// @return LinkedBeacons The array of {CP_IBeacon}s that are currently linked to the {CP_ProtocolAdmin}.
    function getLinkedBeacons() external view returns (CP_IBeacon[] memory);

    //--------------------------------------------------------------------------
    // FeeManager

    /// @notice Returns the {CP_FeeRegistry} address.
    /// @return Address of the {CP_FeeRegistry}.
    function getFeeManager() external view returns (address);

    /// @notice Returns the {CP_ModuleFactory} address.
    /// @return Address of the {CP_ModuleFactory}.
    function getModuleFactory() external view returns (address);

    /// @notice Sets the address of the {CP_FeeRegistry}.
    /// @dev	Can only be accessed by the `COMMUNITY_MULTISIG_ROLE`.
    /// @param  newFeeManager The address of the new {CP_FeeRegistry}.
    function setFeeManager(address newFeeManager) external;

    /// @notice Sets the address of the {CP_ModuleFactory}.
    /// @dev	Can only be accessed by the `COMMUNITY_MULTISIG_ROLE`.
    /// @param  newModuleFactory The address of the new {CP_ModuleFactory}.
    function setModuleFactory(address newModuleFactory) external;

    /// @notice Sets the maximum fee percentage that can be assigned in the linked {CP_FeeRegistry}.
    /// @dev	Can only be accessed by the `COMMUNITY_MULTISIG_ROLE`.
    /// @dev	The given max fee can not be higher than the BPS.
    /// @param  maxFee The max Fee in relation to the BPS.
    function setFeeManagerMaxFee(uint maxFee) external;

    /// @notice Sets the default protocol treasury address in the linked {CP_FeeRegistry}.
    /// @dev	Can only be accessed by the `COMMUNITY_MULTISIG_ROLE`.
    /// @dev	The given treasury address can not be address(0).
    /// @param  _defaultProtocolTreasury The address of the default protocol treasury.
    function setFeeManagerDefaultProtocolTreasury(address _defaultProtocolTreasury)
        external;

    /// @notice Sets the protocol treasury address for a specific workflow in the linked {CP_FeeRegistry}.
    /// @dev	Can only be accessed by the `COMMUNITY_MULTISIG_ROLE`.
    /// @dev	The given treasury address can not be address(0).
    /// @param  workflow The address of the workflow.
    /// @param  treasury The address of the protocol treasury for that specific workflow.
    function setFeeManagerWorkflowTreasuries(address workflow, address treasury)
        external;

    /// @notice Sets the default collateral fee of the protocol in the linked {CP_FeeRegistry}.
    /// @dev	Can only be accessed by the `COMMUNITY_MULTISIG_ROLE`.
    /// @dev	The given fee needs to be less than the BPS.
    /// @param  _defaultCollateralFee The default collateral fee of the protocol in relation to the BPS.
    function setFeeManagerDefaultCollateralFee(uint _defaultCollateralFee)
        external;

    /// @notice Sets the default issuance fee of the protocol in the linked {CP_FeeRegistry}.
    /// @dev	Can only be accessed by the `COMMUNITY_MULTISIG_ROLE`.
    /// @dev	The given fee needs to be less than the BPS.
    /// @param  _defaultIssuanceFee The default issuance fee of the protocol in relation to the BPS.
    function setFeeManagerDefaultIssuanceFee(uint _defaultIssuanceFee) external;

    /// @notice Sets the collateral fee for a specific workflow module function in the linked {CP_FeeRegistry}.
    /// @dev	Can only be accessed by either the `COMMUNITY_MULTISIG_ROLE` or the `TEAM_MULTISIG_ROLE`.
    /// @dev	The given fee needs to be less than the BPS.
    /// @param  workflow The address of the workflow that contains the module function.
    /// @param  module The address of the module that contains the function.
    /// @param  functionSelector The function selector of the target function.
    /// @param  set Boolean that determines if the fee is actually used or not.
    /// @param  fee The collateral fee in relation to the BPS.
    function setFeeManagerCollateralWorkflowFee(
        address workflow,
        address module,
        bytes4 functionSelector,
        bool set,
        uint fee
    ) external;

    /// @notice Sets the issuance fee for a specific workflow module function in the linked {CP_FeeRegistry}.
    /// @dev	Can only be accessed by either the `COMMUNITY_MULTISIG_ROLE` or the `TEAM_MULTISIG_ROLE`.
    /// @dev	The given fee needs to be less than the BPS.
    /// @param  workflow The address of the workflow that contains the module function.
    /// @param  module The address of the module that contains the function.
    /// @param  functionSelector The function selector of the target function.
    /// @param  set Boolean that determines if the fee is actually used or not.
    /// @param  fee The issuance fee in relation to the BPS.
    function setFeeManagerIssuanceWorkflowFee(
        address workflow,
        address module,
        bytes4 functionSelector,
        bool set,
        uint fee
    ) external;

    //--------------------------------------------------------------------------
    // Register Beacons

    /// @notice Registers a {CP_IBeacon} with the provided `metadata` in the target {CP_ModuleFactory}.
    /// @dev	Can only be accessed by either the `COMMUNITY_MULTISIG_ROLE` or the `TEAM_MULTISIG_ROLE`.
    /// @param  metadata The metadata that will be registered.
    /// @param  beacon The {CP_IBeacon} that will be registered.
    function registerMetadataInModuleFactory(
        CP_IModule.Metadata memory metadata,
        CP_IBeacon beacon
    ) external;

    /// @notice Registers an {CP_IBeacon} as a linked beacon that is not a module.
    /// @dev	Can only be accessed by either the `COMMUNITY_MULTISIG_ROLE` or the `TEAM_MULTISIG_ROLE`.
    /// @param  beacon The {CP_IBeacon} that will be registered.
    function registerNonModuleBeacon(CP_IBeacon beacon) external;

    //--------------------------------------------------------------------------
    // Beacon Functions

    //---------------------------
    // Upgrade

    /// @notice Starts the upgrade process of a {CP_IBeacon} by creating a timelock period after
    ///         which the {CP_IBeacon} can be upgraded via `triggerUpgradeBeaconWithTimelock()`.
    /// @dev	This function will override previous timelocks even if they are active.
    /// @dev	Can only be accessed by either the `COMMUNITY_MULTISIG_ROLE` or the `TEAM_MULTISIG_ROLE`.
    /// @param  beacon The address of the {CP_IBeacon} that is intended to be upgraded.
    /// @param  newImplementation The address of the intended new Implementation of the {CP_IBeacon}.
    /// @param  newMinorVersion The intended new minor version of the {CP_IBeacon}.
    /// @param  newPatchVersion The intended new patch version of the {CP_IBeacon}.
    function upgradeBeaconWithTimelock(
        address beacon,
        address newImplementation,
        uint newMinorVersion,
        uint newPatchVersion
    ) external;

    /// @notice Upgrades a {CP_IBeacon} with the data provided by the active timelock.
    /// @dev	Can only be accessed by either the `COMMUNITY_MULTISIG_ROLE` or the `TEAM_MULTISIG_ROLE`.
    /// @param  beacon The address of the {CP_IBeacon} that is intended to be upgraded.
    function triggerUpgradeBeaconWithTimelock(address beacon) external;

    /// @notice Cancels an upgrade of {CP_IBeacon} by setting the active timelock to inactive.
    /// @dev	Can only be accessed by either the `COMMUNITY_MULTISIG_ROLE` or the `TEAM_MULTISIG_ROLE`.
    /// @param  beacon The address of the {CP_IBeacon} for which the timelock should be canceled.
    function cancelUpgrade(address beacon) external;

    /// @notice Sets the timelock period of a {CP_IBeacon} upgrade process.
    /// @dev	Can only be accessed by the `COMMUNITY_MULTISIG_ROLE`.
    /// @param  newtimelockPeriod The new timelock period.
    function setTimelockPeriod(uint newtimelockPeriod) external;

    //---------------------------
    // Emergency Shutdown

    /// @notice Initiates the shutdown of a {CP_IBeacon}.
    /// @dev	Can only be accessed by either the `COMMUNITY_MULTISIG_ROLE` or the `TEAM_MULTISIG_ROLE`.
    /// @param  beacon The address of the {CP_IBeacon} that should be shut down.
    function initiateBeaconShutdown(address beacon) external;

    /// @notice Initiates the shutdown of all linked {CP_IBeacon}s.
    /// @dev	Can only be accessed by either the `COMMUNITY_MULTISIG_ROLE` or the `TEAM_MULTISIG_ROLE`.
    function initiateBeaconShutdownForAllLinkedBeacons() external;

    /// @notice This function forces the upgrade of a beacon and restarts the implementation afterwards.
    /// @dev	Can only be accessed by the `COMMUNITY_MULTISIG_ROLE`.
    /// @param  beacon The address of the {CP_IBeacon} that is intended to be upgraded and restarted.
    /// @param  newImplementation The address of the intended new Implementation of the {CP_IBeacon}.
    /// @param  newMinorVersion The intended new minor version of the {CP_IBeacon}.
    /// @param  newPatchVersion The intended new patch version of the {CP_IBeacon}.
    function forceUpgradeBeaconAndRestartImplementation(
        address beacon,
        address newImplementation,
        uint newMinorVersion,
        uint newPatchVersion
    ) external;

    /// @notice Restarts the {CP_IBeacon} implementation.
    /// @dev	Can only be accessed by the `COMMUNITY_MULTISIG_ROLE`.
    /// @param  beacon The address of the {CP_IBeacon} that should restarted.
    function restartBeaconImplementation(address beacon) external;

    //---------------------------
    // Ownable2Step

    /// @notice Accepts the ownership over the target address.
    /// @dev	Can only be accessed by the `COMMUNITY_MULTISIG_ROLE` or `TEAM_MULTISIG_ROLE`.
    /// @param  adr The address of target that wants to hand over the ownership.
    function acceptOwnership(address adr) external;
}
