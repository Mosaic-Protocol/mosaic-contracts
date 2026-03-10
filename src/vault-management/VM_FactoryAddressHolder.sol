// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

/**
 * @title   Mosaic Factory Address Holder
 *
 * @notice  Holder of the factory address.
 *
 * @custom:security-contact security@mosaic.build
 *                          In case of any concerns or findings, please refer to our Security Policy
 *                          at mosaic.build/security or email us directly!
 *
 * @author  Mosaic
 */
contract VM_FactoryAddressHolder {
    //--------------------------------------------------------------------------
    // Storage

    /// @dev    Address of the Factory.
    address internal constant FACTORY_ADDRESS =
        0xC965Be4994AA1E6816776Fc44120F045BBa5FdaD; // This line is automatically replaced with the actual address by the Factory.
}
