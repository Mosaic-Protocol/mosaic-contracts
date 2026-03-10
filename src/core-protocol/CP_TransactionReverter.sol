// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

/**
 * @title   Mosaic Reverter
 *
 * @notice  Enables the Mosaic beacon structure to return a predefined error message in case a paused contract is
 *          called.
 *
 * @dev     Reverts all transactions with a predefined error
 *
 * @custom:security-contact security@mosaic.build
 *                          In case of any concerns or findings, please refer to our Security Policy
 *                          at mosaic.build/security or email us directly!
 *
 * @author  Mosaic
 */
contract CP_TransactionReverter {
    /// @notice The contract that the transactions was meant to interact with is paused.
    error MosaicReverter__ContractPaused();

    fallback() external {
        revert MosaicReverter__ContractPaused();
    }
}
