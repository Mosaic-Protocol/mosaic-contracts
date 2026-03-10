// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.24;

import {T_Blacklist} from "@token/T_Blacklist.sol";

/**
 * @title T_Blacklist_Exposed
 * @dev Contract that exposes internal functions of T_Blacklist for testing purposes
 */
contract T_Blacklist_Exposed is T_Blacklist {
    constructor(
        string memory name_,
        string memory symbol_,
        uint8 decimals_,
        uint initialSupply_
    ) T_Blacklist(name_, symbol_, decimals_, initialSupply_) {}

    /**
     * @dev Exposes the internal _update function for testing
     * @param from_ Address tokens are transferred from
     * @param to_ Address tokens are transferred to
     * @param amount_ Amount of tokens transferred
     */
    function exposed_update(address from_, address to_, uint amount_) public {
        _update(from_, to_, amount_);
    }

    /**
     * @dev Exposes the internal _setBlacklistManager function for testing
     * @param account_ Address to set privileges for
     * @param privileges_ Whether to grant or revoke privileges
     */
    function exposed_setBlacklistManager(address account_, bool privileges_)
        public
    {
        _setBlacklistManager(account_, privileges_);
    }

    function exposed_mint(address to_, uint amount_) public {
        _mint(to_, amount_);
    }

    function exposed_addToBlacklist(address account_) public {
        _addToBlacklist(account_);
    }

    function exposed_removeFromBlacklist(address account_) public {
        _removeFromBlacklist(account_);
    }
}
