// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test, console} from "forge-std/Test.sol";
import {RebaseToken} from "src/RebaseToken.sol";
import {Vault} from "src/Vault.sol";
import {IRebaseToken} from "src/interfaces/IRebaseToken.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {IAccessControl} from "@openzeppelin/contracts/access/IAccessControl.sol";

contract RebaseTokenTest is Test {
    RebaseToken private rebaseToken;
    Vault private vault;

    address public OWNER = makeAddr("owner");
    address public USER = makeAddr("user");
    address public USER2 = makeAddr("user2");

    uint256 constant STARTING_BALANCE = 1 ether;
    uint256 constant MIN_AMOUNT = 1e5;
    uint256 constant MAX_AMOUNT = type(uint32).max;
    uint256 constant MIN_TIMESTAMP = 1000;
    uint256 constant MAX_TIMESTAMP = type(uint32).max;
    uint256 constant INTEREST_RATE = 4e10;

    function setUp() public {
        // Impersonate the 'owner' address for deployments and role granting
        vm.startPrank(OWNER);
    
        rebaseToken = new RebaseToken();
    
        // Deploy Vault: requires IRebaseToken.
        // Direct casting (IRebaseToken(rebaseToken)) is invalid.
        // Correct way: cast rebaseToken to address, then to IRebaseToken.
        vault = new Vault(IRebaseToken(address(rebaseToken)));
    
        // Grant the MINT_AND_BURN_ROLE to the Vault contract.
        // The grantMintAndBurnRole function expects an address.
        rebaseToken.grantMintAndBurnRole(address(vault));
    
        // Send 1 ETH to the Vault to simulate initial funds.
        // The target address must be cast to 'payable'.
        vm.deal(OWNER, 100 ether);
        (bool success, ) = payable(address(vault)).call{value: STARTING_BALANCE}("");
        require(success, "ETH transfer failed");
        // It's good practice to handle the success flag, though omitted for brevity here.
    
        // Stop impersonating the 'owner'
        vm.stopPrank();
    }

    function testUnauthorizedUserCannotCallMintAndBurn() public {
        vm.startPrank(USER);
        vm.expectRevert(
            abi.encodeWithSelector(
                IAccessControl.AccessControlUnauthorizedAccount.selector,
                USER,
                keccak256("MINT_AND_BURN_ROLE")
            )
        );
        rebaseToken.mint(USER, MIN_AMOUNT, rebaseToken.getInterestRate());
        vm.expectRevert(
            abi.encodeWithSelector(
                IAccessControl.AccessControlUnauthorizedAccount.selector,
                USER,
                keccak256("MINT_AND_BURN_ROLE")
            )
        );
        rebaseToken.burn(USER, MIN_AMOUNT);
        vm.stopPrank();
    }

    function testGetRebaseTokenAddress() public view {
        assertEq(vault.getRebaseTokenAddress(), address(rebaseToken));
    }
}