pragma solidity ^0.8.24;

import {CP_Beacon} from "@cp/CP_Beacon.sol";

contract CP_Beacon_Exposed is CP_Beacon {
    bool useOriginal_setImplementation = true;

    constructor(
        address reverter,
        address owner,
        uint _majorVersion,
        address _implementation,
        uint _minorVersion,
        uint _patchVersion
    )
        CP_Beacon(
            reverter,
            owner,
            _majorVersion,
            _implementation,
            _minorVersion,
            _patchVersion
        )
    {}

    function get_implementation() public view returns (address) {
        return _implementationAddress;
    }

    // _setImplementation

    function flipUseOriginal_setImplementation() external {
        useOriginal_setImplementation = !useOriginal_setImplementation;
    }

    function original_setImplementation(
        address newImplementation,
        bool overrideShutdown
    ) public {
        _setImplementation(newImplementation, overrideShutdown);
    }

    function _setImplementation(
        address newImplementation,
        bool overrideShutdown
    ) internal virtual override {
        if (useOriginal_setImplementation) {
            super._setImplementation(newImplementation, overrideShutdown);
        } else {
            // noop
        }
    }
}
