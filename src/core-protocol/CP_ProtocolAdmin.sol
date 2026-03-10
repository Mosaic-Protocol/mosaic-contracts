// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// Internal Interfaces
import {CP_IProtocolAdmin} from "@cp/interfaces/CP_IProtocolAdmin.sol";
import {CP_IFeeRegistry} from "@cp/interfaces/CP_IFeeRegistry.sol";
import {CP_IBeacon} from "@cp/interfaces/CP_IBeacon.sol";
import {
    CP_IModuleFactory,
    CP_IModule
} from "@cp/interfaces/CP_IModuleFactory.sol";

// Internal Dependencies
import {CP_Beacon} from "@cp/CP_Beacon.sol";

// External Dependencies
import {
    ERC165Upgradeable
} from "@oz-up/utils/introspection/ERC165Upgradeable.sol";
import {Initializable} from "@oz-up/proxy/utils/Initializable.sol";
import {
    AccessControlUpgradeable
} from "@oz-up/access/AccessControlUpgradeable.sol";
import {Ownable2Step} from "@oz/access/Ownable2Step.sol";

/**
 * @title   Mosaic Governor Contract
 *
 * @notice  This contract manages various administrative functions that can be executed only by
 *          specified multisig addresses. It supports upgrades to {CP_IBeacon} contracts through
 *          role-based permissions, enabling a timelocked upgrade process and emergency procedures.
 *
 *  @dev    Inherits from {ERC165Upgradeable} for interface detection, {AccessControlUpgradeable} for role-based
 *          access control, and implements the {CP_IProtocolAdmin} interface for governance
 *          functionalities, i.e. setting the fee manager, setting the timelock, upgrading the
 *          beacons and exposing the emergency shutdown.
 *
 * @custom:security-contact security@mosaic.build
 *                          In case of any concerns or findings, please refer to our Security Policy
 *                          at mosaic.build/security or email us directly!
 *
 * @author  Mosaic
 */
contract CP_ProtocolAdmin is
    ERC165Upgradeable,
    CP_IProtocolAdmin,
    AccessControlUpgradeable
{
    /// @inheritdoc ERC165Upgradeable
    function supportsInterface(bytes4 interfaceId)
        public
        view
        virtual
        override(AccessControlUpgradeable, ERC165Upgradeable)
        returns (bool)
    {
        return interfaceId == type(CP_IProtocolAdmin).interfaceId
            || super.supportsInterface(interfaceId);
    }
    //--------------------------------------------------------------------------
    // Modifier

    /// @dev	Modifier to guarantee function is only callable by the linked {CP_ModuleFactory}.
    modifier onlyLinkedModuleFactory() {
        if (_msgSender() != address(moduleFactory)) {
            revert Governor__OnlyLinkedModuleFactory();
        }
        _;
    }

    /// @dev	Modifier to guarantee linked {CP_IBeacon}s are not empty.
    modifier linkedBeaconsEmpty() {
        if (linkedBeacons.length != 0) {
            revert Governor__LinkedBeaconsNotEmpty();
        }
        _;
    }

    /// @dev	Modifier to guarantee the given address is valid.
    modifier validAddress(address adr) {
        if (adr == address(0)) {
            revert Governor__InvalidAddress(adr);
        }
        _;
    }

    /// @dev	Modifier to guarantee the given timelock period is valid.
    modifier validTimelockPeriod(uint amt) {
        if (amt < 48 hours) {
            revert Governor__InvalidTimelockPeriod(amt);
        }
        _;
    }

    /// @dev	Modifier to guarantee the given {CP_IBeacon} is accessible.
    modifier accessibleBeacon(address target) {
        if (!_isBeaconAccessible(target)) {
            revert Governor__BeaconNotAccessible(target);
        }

        _;
    }

    /// @dev	Modifier to guarantee only the community or team multisig can call the function.
    modifier onlyCommunityOrTeamMultisig() {
        address sender = _msgSender();
        if (
            !hasRole(COMMUNITY_MULTISIG_ROLE, sender)
                && !hasRole(TEAM_MULTISIG_ROLE, sender)
        ) {
            revert Governor__OnlyCommunityOrTeamMultisig();
        }
        _;
    }

    /// @dev	Modifier to check if the upgrade process for the given {CP_IBeacon} is already started.
    modifier upgradeProcessAlreadyStarted(address beacon) {
        // if timelock not active
        if (!beaconTimelock[beacon].timelockActive) {
            revert Governor__UpgradeProcessNotStarted();
        }
        _;
    }

    /// @dev	Modifier to check if the timelock period for the given {CP_IBeacon} is exceeded.
    modifier timelockPeriodExceeded(address beacon) {
        if (block.timestamp < beaconTimelock[beacon].timelockUntil) {
            revert Governor__TimelockPeriodNotExceeded();
        }
        _;
    }

    //--------------------------------------------------------------------------
    // Storage

    /// @dev	Role of the community multisig.
    bytes32 public constant COMMUNITY_MULTISIG_ROLE = "0x01";
    /// @dev	Role of the team multisig.
    bytes32 public constant TEAM_MULTISIG_ROLE = "0x02";

    /// @dev	{CP_FeeRegistry} contract.
    CP_IFeeRegistry private feeManager;
    /// @dev	{CP_ModuleFactory} contract.
    CP_IModuleFactory private moduleFactory;

    /// @dev	Array of {CP_IBeacon}s that are linked to this {CP_ProtocolAdmin},
    ///         populated via `moduleFactoryInitCallback`.
    CP_IBeacon[] private linkedBeacons;

    /// @dev    Length of each timelock.
    uint public timelockPeriod;
    /// @dev    Struct to store timelock information for each {CP_IBeacon}.
    mapping(address beacon => CP_IProtocolAdmin.Timelock timelock) private
        beaconTimelock;

    /// @dev    Storage gap for future upgrades.
    uint[50] private __gap;

    //--------------------------------------------------------------------------
    // Constructor

    constructor() {
        _disableInitializers();
    }

    //--------------------------------------------------------------------------
    // Initialization

    /// @inheritdoc CP_IProtocolAdmin
    function init(
        address _communityMultisig,
        address _teamMultisig,
        uint _timelockPeriod,
        address _feeManager,
        address _moduleFactory
    )
        external
        initializer
        validAddress(_communityMultisig)
        validAddress(_teamMultisig)
        validTimelockPeriod(_timelockPeriod)
    {
        __AccessControl_init();

        // -> set COMMUNITY_MULTISIG_ROLE as admin of itself
        _setRoleAdmin(COMMUNITY_MULTISIG_ROLE, COMMUNITY_MULTISIG_ROLE);
        // -> set COMMUNITY_MULTISIG_ROLE as admin of DEFAULT_ADMIN_ROLE
        _setRoleAdmin(DEFAULT_ADMIN_ROLE, COMMUNITY_MULTISIG_ROLE);

        // Set up TEAM_MULTISIG_ROLE role structure:
        // -> set COMMUNITY_MULTISIG_ROLE as admin of TEAM_MULTISIG_ROLE
        _setRoleAdmin(TEAM_MULTISIG_ROLE, COMMUNITY_MULTISIG_ROLE);

        // grant COMMUNITY_MULTISIG_ROLE to specified address
        _grantRole(COMMUNITY_MULTISIG_ROLE, _communityMultisig);
        // grant COMMUNITY_MULTISIG_ROLE to specified address
        _grantRole(TEAM_MULTISIG_ROLE, _teamMultisig);

        // set timelock period
        _setTimelockPeriod(_timelockPeriod);

        // set fee manager
        _setFeeManager(_feeManager);
        // set module factory
        _setModuleFactory(_moduleFactory);
    }

    /// @inheritdoc CP_IProtocolAdmin
    function moduleFactoryInitCallback(CP_IBeacon[] calldata registeredBeacons)
        external
        onlyLinkedModuleFactory
        linkedBeaconsEmpty
    {
        // Make sure Beacons are accessible for Governor
        uint length = registeredBeacons.length;
        for (uint i = 0; i < length; i++) {
            if (!_isBeaconAccessible(address(registeredBeacons[i]))) {
                revert Governor__BeaconNotAccessible(address(
                        registeredBeacons[i]
                    ));
            }
        }

        linkedBeacons = registeredBeacons;
    }

    //--------------------------------------------------------------------------
    // Getter Functions

    /// @inheritdoc CP_IProtocolAdmin
    function getBeaconTimelock(address beacon)
        external
        view
        returns (Timelock memory)
    {
        return beaconTimelock[beacon];
    }

    /// @inheritdoc CP_IProtocolAdmin
    function getLinkedBeacons() external view returns (CP_IBeacon[] memory) {
        return linkedBeacons;
    }

    //--------------------------------------------------------------------------
    // FeeManager Functions

    /// @inheritdoc CP_IProtocolAdmin
    function getFeeManager() external view returns (address) {
        return address(feeManager);
    }

    /// @inheritdoc CP_IProtocolAdmin
    function setFeeManager(address newFeeManager)
        external
        onlyRole(COMMUNITY_MULTISIG_ROLE)
    {
        _setFeeManager(newFeeManager);
    }

    /// @inheritdoc CP_IProtocolAdmin
    function getModuleFactory() external view returns (address) {
        return address(moduleFactory);
    }

    /// @inheritdoc CP_IProtocolAdmin
    function setModuleFactory(address newModuleFactory)
        external
        onlyRole(COMMUNITY_MULTISIG_ROLE)
    {
        _setModuleFactory(newModuleFactory);
    }

    /// @inheritdoc CP_IProtocolAdmin
    function setFeeManagerMaxFee(uint maxFee)
        external
        onlyRole(COMMUNITY_MULTISIG_ROLE)
    {
        feeManager.setMaxFee(maxFee);
    }

    /// @inheritdoc CP_IProtocolAdmin
    function setFeeManagerDefaultProtocolTreasury(address _defaultProtocolTreasury)
        external
        onlyRole(COMMUNITY_MULTISIG_ROLE)
    {
        feeManager.setDefaultProtocolTreasury(_defaultProtocolTreasury);
    }

    /// @inheritdoc CP_IProtocolAdmin
    function setFeeManagerWorkflowTreasuries(address workflow, address treasury)
        external
        onlyRole(COMMUNITY_MULTISIG_ROLE)
    {
        feeManager.setWorkflowTreasury(workflow, treasury);
    }

    /// @inheritdoc CP_IProtocolAdmin
    function setFeeManagerDefaultCollateralFee(uint _defaultCollateralFee)
        external
        onlyRole(COMMUNITY_MULTISIG_ROLE)
    {
        feeManager.setDefaultCollateralFee(_defaultCollateralFee);
    }

    /// @inheritdoc CP_IProtocolAdmin
    function setFeeManagerDefaultIssuanceFee(uint _defaultIssuanceFee)
        external
        onlyRole(COMMUNITY_MULTISIG_ROLE)
    {
        feeManager.setDefaultIssuanceFee(_defaultIssuanceFee);
    }

    /// @inheritdoc CP_IProtocolAdmin
    function setFeeManagerCollateralWorkflowFee(
        address workflow,
        address module,
        bytes4 functionSelector,
        bool set,
        uint fee
    ) external onlyCommunityOrTeamMultisig {
        feeManager.setCollateralWorkflowFee(
            workflow, module, functionSelector, set, fee
        );
    }

    /// @inheritdoc CP_IProtocolAdmin
    function setFeeManagerIssuanceWorkflowFee(
        address workflow,
        address module,
        bytes4 functionSelector,
        bool set,
        uint fee
    ) external onlyCommunityOrTeamMultisig {
        feeManager.setIssuanceWorkflowFee(
            workflow, module, functionSelector, set, fee
        );
    }

    //--------------------------------------------------------------------------
    // Register Beacons

    /// @inheritdoc CP_IProtocolAdmin
    function registerMetadataInModuleFactory(
        CP_IModule.Metadata memory metadata,
        CP_IBeacon beacon
    ) external onlyCommunityOrTeamMultisig {
        _addBeaconToLinkedBeacons(beacon);
        moduleFactory.registerMetadata(metadata, beacon);
    }

    /// @inheritdoc CP_IProtocolAdmin
    function registerNonModuleBeacon(CP_IBeacon beacon)
        external
        onlyCommunityOrTeamMultisig
    {
        _addBeaconToLinkedBeacons(beacon);
    }

    //--------------------------------------------------------------------------
    // Beacon Functions
    //---------------------------
    // Upgrade

    /// @inheritdoc CP_IProtocolAdmin
    function upgradeBeaconWithTimelock(
        address beacon,
        address newImplementation,
        uint newMinorVersion,
        uint newPatchVersion
    )
        external
        onlyCommunityOrTeamMultisig
        accessibleBeacon(beacon)
        validAddress(newImplementation)
    {
        beaconTimelock[beacon] = Timelock(
            true,
            block.timestamp + timelockPeriod,
            newImplementation,
            newMinorVersion,
            newPatchVersion
        );

        emit BeaconTimelockStarted(
            beacon,
            newImplementation,
            newMinorVersion,
            newPatchVersion,
            block.timestamp + timelockPeriod
        );
    }

    /// @inheritdoc CP_IProtocolAdmin
    function triggerUpgradeBeaconWithTimelock(address beacon)
        external
        onlyCommunityOrTeamMultisig
        accessibleBeacon(beacon)
        upgradeProcessAlreadyStarted(beacon)
        timelockPeriodExceeded(beacon)
    {
        // set timelock to inactive
        beaconTimelock[beacon].timelockActive = false;

        // Upgrade beacon
        CP_IBeacon(beacon)
            .upgradeTo(
                beaconTimelock[beacon].intendedImplementation,
                beaconTimelock[beacon].intendedMinorVersion,
                beaconTimelock[beacon].intendedPatchVersion,
                false // this is not intended to override a shutdown
            );

        emit BeaconUpgraded(
            beacon,
            beaconTimelock[beacon].intendedImplementation,
            beaconTimelock[beacon].intendedMinorVersion,
            beaconTimelock[beacon].intendedPatchVersion
        );
    }

    /// @inheritdoc CP_IProtocolAdmin
    function cancelUpgrade(address beacon)
        external
        onlyCommunityOrTeamMultisig
        upgradeProcessAlreadyStarted(beacon)
    {
        beaconTimelock[beacon].timelockActive = false;
        emit BeaconUpgradedCanceled(beacon);
    }

    /// @inheritdoc CP_IProtocolAdmin
    function setTimelockPeriod(uint newTimelockPeriod)
        external
        onlyRole(COMMUNITY_MULTISIG_ROLE)
    {
        _setTimelockPeriod(newTimelockPeriod);
    }

    //---------------------------
    // Emergency Shutdown

    /// @inheritdoc CP_IProtocolAdmin
    function initiateBeaconShutdown(address beacon)
        external
        onlyCommunityOrTeamMultisig
        accessibleBeacon(beacon)
    {
        CP_IBeacon(beacon).shutDownImplementation();
        emit BeaconShutdownInitiated(beacon);
    }

    /// @inheritdoc CP_IProtocolAdmin
    function initiateBeaconShutdownForAllLinkedBeacons()
        external
        onlyCommunityOrTeamMultisig
    {
        uint length = linkedBeacons.length;
        for (uint i = 0; i < length; i++) {
            linkedBeacons[i].shutDownImplementation();
            emit BeaconShutdownInitiated(address(linkedBeacons[i]));
        }
    }

    /// @inheritdoc CP_IProtocolAdmin
    function forceUpgradeBeaconAndRestartImplementation(
        address beacon,
        address newImplementation,
        uint newMinorVersion,
        uint newPatchVersion
    )
        external
        onlyRole(COMMUNITY_MULTISIG_ROLE)
        accessibleBeacon(beacon)
        validAddress(newImplementation)
    {
        CP_IBeacon(beacon)
            .upgradeTo(
                newImplementation, newMinorVersion, newPatchVersion, true
            );
        emit BeaconForcefullyUpgradedAndImplementationRestarted(
            beacon, newImplementation, newMinorVersion, newPatchVersion
        );
    }

    /// @inheritdoc CP_IProtocolAdmin
    function restartBeaconImplementation(address beacon)
        external
        onlyRole(COMMUNITY_MULTISIG_ROLE)
        accessibleBeacon(beacon)
    {
        CP_IBeacon(beacon).restartImplementation();
        emit BeaconImplementationRestarted(beacon);
    }

    //---------------------------
    // Ownable2Step

    /// @inheritdoc CP_IProtocolAdmin
    function acceptOwnership(address adr) external onlyCommunityOrTeamMultisig {
        if (adr.code.length == 0) {
            revert Governor__CallToTargetContractFailed();
        }

        (bool success,) =
            adr.call(abi.encodeCall(Ownable2Step.acceptOwnership, ()));

        // if the call is not a success
        if (!success) {
            revert Governor__CallToTargetContractFailed();
        }
        emit OwnershipAccepted(adr);
    }

    //--------------------------------------------------------------------------
    // Internal Functions

    /// @dev	sets the internal {CP_FeeRegistry} address.
    /// @param  newFeeManager the address of the new {CP_FeeRegistry}.
    function _setFeeManager(address newFeeManager)
        internal
        validAddress(newFeeManager)
    {
        feeManager = CP_IFeeRegistry(newFeeManager);
        emit FeeManagerUpdated(newFeeManager);
    }

    /// @dev	sets the internal timelock period.
    /// @param  newTimelockPeriod the new timelock period.
    function _setTimelockPeriod(uint newTimelockPeriod)
        internal
        validTimelockPeriod(newTimelockPeriod)
    {
        timelockPeriod = newTimelockPeriod;
        emit TimelockPeriodSet(newTimelockPeriod);
    }

    /// @dev	sets the internal {CP_ModuleFactory} address.
    /// @param  newModuleFactory the address of the new {CP_ModuleFactory}.
    function _setModuleFactory(address newModuleFactory)
        internal
        validAddress(newModuleFactory)
    {
        moduleFactory = CP_IModuleFactory(newModuleFactory);
        emit ModuleFactoryUpdated(newModuleFactory);
    }

    /// @dev	Internal function that checks if target address is a {CP_IBeacon}
    ///         and this contract has the ownership of it.
    function _isBeaconAccessible(address target) internal returns (bool) {
        // Check if target is a contract
        if (target.code.length == 0) {
            return false;
        }

        // Check if target address supports Mosaic {CP_IBeacon} interface
        (bool success, bytes memory result) = target.call(
            abi.encodeCall(
                CP_Beacon.supportsInterface, (type(CP_IBeacon).interfaceId)
            )
        );

        // if target does not support the beacon interface return false
        if (!(success && result.length != 0 && abi.decode(result, (bool)))) {
            return false;
        }

        // Check if target is ownable and who the owner is
        (success, result) = target.call(abi.encodeWithSignature("owner()"));

        // if not ownable or owner is not this contract return false
        if (!(success && result.length != 0
                    && address(this) == abi.decode(result, (address)))) return false;

        // we are here, that means target is owned by this address and mosaic beacon
        return true;
    }

    /// @dev	Internal function that adds a beacon to the linked beacons array.
    /// @param  beacon The beacon to add.
    function _addBeaconToLinkedBeacons(CP_IBeacon beacon)
        internal
        accessibleBeacon(address(beacon))
    {
        linkedBeacons.push(beacon);
        emit BeaconAddedToLinkedBeacons(address(beacon));
    }
}
