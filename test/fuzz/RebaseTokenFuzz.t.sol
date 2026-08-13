// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test, console} from "forge-std/Test.sol";
import {RebaseToken} from "src/RebaseToken.sol";
import {Vault} from "src/Vault.sol";
import {IRebaseToken} from "src/interfaces/IRebaseToken.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";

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

    function addRewardsToVault(uint256 _amount) public {
        (bool success, ) = payable(address(vault)).call{value: _amount}("");
        require(success, "ETH transfer failed");
    }

    // Test if interest accrues linearly after a deposit.
    // 'amount' will be a fuzzed input.
    function testDepositLinear(uint256 amount) public {
        // Constrain the fuzzed 'amount' to a practical range.
        // Min: 0.00001 ETH (1e5 wei), Max: type(uint96).max to avoid overflows.
        amount = bound(amount, MIN_AMOUNT, MAX_AMOUNT);
    
        // 1. User deposits 'amount' ETH
        vm.startPrank(USER); // Actions performed as 'user'
        vm.deal(USER, amount); // Give 'user' the 'amount' of ETH to deposit
        vault.deposit{value: amount}();
    
        // 2. Check initial rebase token balance for 'user'
        uint256 initialBalance = rebaseToken.balanceOf(USER);
        console.log("User rate:", rebaseToken.getUserInterestRate(USER));
        console.log("Time elapsed:", block.timestamp - rebaseToken.getUserLastUpdatedTimestamp(USER));
        console.log("Difference: ", initialBalance - amount);
        assertApproxEqAbs(initialBalance, amount, 1);
    
        // 3. Warp time forward and check balance again
        vm.warp(block.timestamp + 1 days);
        uint256 balanceAfterFirstWarp = rebaseToken.balanceOf(USER);
        uint256 interestFirstPeriod = balanceAfterFirstWarp - initialBalance;
        assertGt(balanceAfterFirstWarp, initialBalance);
    
        // 4. Warp time forward by the same amount and check balance again
        vm.warp(block.timestamp + 1 days); // Warp by another 'timeDelta'
        uint256 balanceAfterSecondWarp = rebaseToken.balanceOf(USER);
        uint256 interestSecondPeriod = balanceAfterSecondWarp - balanceAfterFirstWarp;
        assertGt(balanceAfterSecondWarp, balanceAfterFirstWarp);
    
        // Assert that interestFirstPeriod == interestSecondPeriod for linear accrual.
        assertApproxEqAbs(interestFirstPeriod, interestSecondPeriod, 1);
    
        vm.stopPrank();
    }

    function testRedeemStraightAway(uint256 amount) public {
        amount = bound(amount, MIN_AMOUNT, MAX_AMOUNT);
        vm.startPrank(USER);
        vm.deal(USER, amount);
        vault.deposit{value: amount}();
        assertEq(rebaseToken.balanceOf(USER), amount);

        vault.redeem(type(uint256).max);
        assertEq(rebaseToken.balanceOf(USER), 0);
        assertEq(USER.balance, amount);
        vm.stopPrank();
    }

    function testRedeemAfterTimeHadPassed(uint256 depositAmount, uint256 time) public {
        time = bound(time, MIN_TIMESTAMP, MAX_TIMESTAMP);
        depositAmount = bound(depositAmount, MIN_AMOUNT, MAX_AMOUNT);

        vm.deal(USER, depositAmount);
        vm.prank(USER);
        vault.deposit{value: depositAmount}();

        // Warp forward in time to accrue interest
        vm.warp(block.timestamp + time);
        uint256 balanceAfterTime = rebaseToken.balanceOf(USER);

        // Calculate accrued interest rewards needed in the vault
        uint256 rewards = balanceAfterTime - depositAmount;

        // Fund the vault with the missing reward ETH so it can pay out the interest
        vm.deal(address(vault), address(vault).balance + rewards);

        uint256 ethBalanceBefore = USER.balance;

        // Redeem the user's entire interest-inclusive balance using max uint
        vm.prank(USER);
        vault.redeem(type(uint256).max);

        uint256 ethBalanceAfter = USER.balance;
        
        // Assert the user received their original deposit + interest in ETH
        assertEq(ethBalanceAfter - ethBalanceBefore, balanceAfterTime);
        assertEq(rebaseToken.balanceOf(USER), 0);
    }

    function testTransfer(uint256 balance, uint256 amountToSend) public {
        balance = bound(balance, 2*MIN_AMOUNT, MAX_AMOUNT);
        amountToSend = bound(amountToSend, MIN_AMOUNT, balance - MIN_AMOUNT);

        vm.deal(USER, balance);
        vm.prank(USER);
        vault.deposit{value: balance}();

        uint256 userBalance = rebaseToken.balanceOf(USER);
        uint256 user2Balance = rebaseToken.balanceOf(USER2);
        assertEq(userBalance, balance);
        assertEq(user2Balance, 0);

        vm.prank(OWNER);
        rebaseToken.setInterestRate(INTEREST_RATE);

        vm.prank(USER);
        rebaseToken.transfer(USER2, amountToSend);
        uint256 userBalanceAfterTransfer = rebaseToken.balanceOf(USER);
        uint256 user2BalanceAfterTransfer = rebaseToken.balanceOf(USER2);
        assertEq(userBalanceAfterTransfer, userBalance - amountToSend);
        assertEq(user2BalanceAfterTransfer, amountToSend);

        assertEq(rebaseToken.getUserInterestRate(USER), 5e10);
        assertEq(rebaseToken.getUserInterestRate(USER2), 5e10);
    }

    function testUnauthorizedUserCannotSetInterestRate(uint256 newInterestRate) public {
        vm.prank(USER);
        vm.expectRevert(
            abi.encodeWithSelector(
                Ownable.OwnableUnauthorizedAccount.selector, 
                USER
            )
        );
        rebaseToken.setInterestRate(newInterestRate);
    }

    function testGetPrincipleAmount(uint256 amount) public {
        amount = bound(amount, MIN_AMOUNT, MAX_AMOUNT);
        vm.deal(USER, amount);
        vm.prank(USER);
        vault.deposit{value: amount}();
        assertEq(rebaseToken.principleBalanceOf(USER), amount);

        vm.warp(block.timestamp + 1 hours);
        assertEq(rebaseToken.principleBalanceOf(USER), amount);
    }

    function testInterestRateCanOnlyDecrease(uint256 newInterestRate) public {
        uint256 interestRate = rebaseToken.getInterestRate();
        newInterestRate = bound(newInterestRate, interestRate, type(uint96).max);
        vm.prank(OWNER);
        vm.expectRevert(
            abi.encodeWithSelector(
                RebaseToken.RebaseToken__InterestRateCanOnlyDecrease.selector,
                interestRate,
                newInterestRate
            )
        );
        rebaseToken.setInterestRate(newInterestRate);
    }
}