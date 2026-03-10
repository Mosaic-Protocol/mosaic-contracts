// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";

// Internal Libraries
import {L_Metadata} from "@lib/L_Metadata.sol";

// Internal Interfaces
import {CP_IModule} from "@cp/interfaces/CP_IModule.sol";

contract L_MetadataTest is Test {
    function setUp() public {}

    /// @dev The identifier is defined as the hash of the major version, url
    ///      and title.
    function testIdentifier(CP_IModule.Metadata memory data) public {
        bytes32 got = L_Metadata.identifier(data);
        bytes32 want =
            keccak256(abi.encode(data.majorVersion, data.url, data.title));

        assertEq(got, want);
    }

    function testMetadataIsValid(
        uint majorVersion,
        uint minorVersion,
        uint patchVersion,
        string memory url,
        string memory title
    ) public {
        vm.assume(majorVersion != 0 || minorVersion != 0 || patchVersion != 0);
        vm.assume(bytes(url).length != 0);
        vm.assume(bytes(title).length != 0);

        CP_IModule.Metadata memory data = CP_IModule.Metadata(
            majorVersion, minorVersion, patchVersion, url, title
        );

        assertTrue(L_Metadata.isValid(data));
    }

    function testMetadataInvalidIfURLEmpty(
        uint majorVersion,
        uint minorVersion,
        uint patchVersion
    ) public {
        vm.assume(majorVersion != 0 || minorVersion != 0 || patchVersion != 0);
        CP_IModule.Metadata memory data = CP_IModule.Metadata(
            majorVersion, minorVersion, patchVersion, "", "title"
        );

        assertTrue(!L_Metadata.isValid(data));
    }

    function testMetadataInvalidIfTitleEmpty(
        uint majorVersion,
        uint minorVersion,
        uint patchVersion
    ) public {
        vm.assume(majorVersion != 0 || minorVersion != 0 || patchVersion != 0);

        CP_IModule.Metadata memory data = CP_IModule.Metadata(
            majorVersion, minorVersion, patchVersion, "url", ""
        );

        assertTrue(!L_Metadata.isValid(data));
    }

    function testMetadataInvalidIfVersionOnlyZero(
        uint majorVersion,
        uint minorVersion,
        uint patchVersion
    ) public {
        CP_IModule.Metadata memory data = CP_IModule.Metadata(
            majorVersion, minorVersion, patchVersion, "url", "title"
        );
        if (majorVersion == 0 && minorVersion == 0 && patchVersion == 0) {
            assertFalse(L_Metadata.isValid(data));
        } else {
            assertTrue(L_Metadata.isValid(data));
        }
    }
}
