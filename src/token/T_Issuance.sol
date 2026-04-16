// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// External Interfaces
import {T_IIssuance} from "@token/interfaces/T_IIssuance.sol";

// External Dependencies
import {ERC20, ERC20Capped} from "@oz/token/ERC20/extensions/ERC20Capped.sol";
import {Ownable} from "@oz/access/Ownable.sol";

/**
 * @title   Mosaic ERC20 Issuance Token
 *
 * @notice  This contract creates an {ERC20} token with a supply cap and a
 *          whitelist-based permission system for minting and burning tokens.
 *
 * @dev     The contract implements the following key functionalities:
 *          - Role-based access control through a minter whitelist
 *          - Controlled token issuance (minting) by authorized addresses only
 *          - Controlled token redemption (burning) by authorized addresses only
 *          - Hard cap on total token supply to prevent inflation
 *
 * @custom:setup    This contract requires the following MANDATORY setup steps:
 *
 *                  Set Minter:
 *                     - Purpose: The contract needs a minter to handle token
 *                                minting and burning operations. Without this
 *                                permission, the workflow cannot mint or burn
 *                                tokens.
 *                     - How:     The owner of the contract must call the
 *                                setMinter function to authorize the Funding
 *                                Manager of the workflow
 *                     - Example: token.setMinter(fundingManagerAddress, true);
 *
 * @custom:security-contact security@mosaic.build
 *                          In case of any concerns or findings, please refer to
 *                          our Security Policy at mosaic.build/security or
 *                          email us directly!
 *
 * @author Mosaic
 */
contract T_Issuance is T_IIssuance, ERC20Capped, Ownable {
    /// @dev    Revert when attempting to change minter status after it has been locked.
    error T_IIssuance__MinterLocked();

    // State Variables
    /// @dev    The mapping of allowed minters.
    mapping(address => bool) public allowedMinters;
    /// @dev    The number of decimals of the token.
    uint8 internal immutable _decimals;
    /// @dev    If true, minter status cannot be changed. Once set during init,
    ///         this prevents the owner from later revoking minter access and
    ///         bricking the bonding curve. Should be set to true after init.
    bool public minterLocked;

    /// @dev    Emitted when minter lock status changes.
    event MinterLockChanged(bool locked);

    // --------------------------------------------------------------------------
    // Modifiers

    /// @dev    Modifier to guarantee the caller is a minter.
    modifier onlyMinter() {
        if (!allowedMinters[_msgSender()]) {
            revert IERC20Issuance__CallerIsNotMinter();
        }
        _;
    }

    // --------------------------------------------------------------------------
    // Constructor

    /// @notice Constructor for T_Issuance.
    /// @param  name_ The name of the token.
    /// @param  symbol_ The symbol of the token.
    /// @param  decimals_ The number of decimals of the token.
    /// @param  maxSupply_ The maximum supply of the token.
    constructor(
        string memory name_,
        string memory symbol_,
        uint8 decimals_,
        uint maxSupply_
    ) ERC20(name_, symbol_) ERC20Capped(maxSupply_) Ownable(_msgSender()) {
        _decimals = decimals_;
    }

    // --------------------------------------------------------------------------
    // External Functions

    function decimals() public view override returns (uint8) {
        return _decimals;
    }

    /// @inheritdoc T_IIssuance
    function setMinter(address _minter, bool _allowed) external onlyOwner {
        if (minterLocked) {
            revert T_IIssuance__MinterLocked();
        }
        _setMinter(_minter, _allowed);
    }

    /// @notice Permanently locks minter management. Once called, minter status
    ///         cannot be changed — preventing the owner from revoking minter
    ///         access and bricking the bonding curve.
    /// @dev    Should be called after init once the funding manager is set.
    function lockMinter() external onlyOwner {
        minterLocked = true;
        emit MinterLockChanged(true);
    }

    /// @inheritdoc T_IIssuance
    function mint(address _to, uint _amount) external onlyMinter {
        _mint(_to, _amount);
    }

    /// @inheritdoc T_IIssuance
    function burn(address _from, uint _amount) external onlyMinter {
        _burn(_from, _amount);
    }

    /// @inheritdoc T_IIssuance
    function spendAllowance(address _from, address _spender, uint _amount)
        external
        onlyMinter
    {
        _spendAllowance(_from, _spender, _amount);
    }

    // --------------------------------------------------------------------------
    // Internal Functions

    /// @notice Sets the minting rights of an address.
    /// @param  _minter The address of the minter.
    /// @param  _allowed If the address is allowed to mint or not.
    function _setMinter(address _minter, bool _allowed) internal {
        allowedMinters[_minter] = _allowed;
        emit MinterSet(_minter, _allowed);
    }
}
