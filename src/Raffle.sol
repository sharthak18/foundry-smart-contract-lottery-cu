// Layout of Contract:
// version
// imports
// errors
// interfaces, libraries, contracts
// Type declarations
// State variables
// Events
// Modifiers
// Functions

// Layout of Functions:
// constructor
// receive function (if exists)
// fallback function (if exists)
// external
// public
// internal
// private
// view & pure functions

// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;

import {VRFConsumerBaseV2Plus} from "@chainlink/contracts/src/v0.8/vrf/dev/VRFConsumerBaseV2Plus.sol";
import {VRFV2PlusClient} from "lib/chainlink-brownie-contracts/contracts/src/v0.8/vrf/dev/libraries/VRFV2PlusClient.sol";


/**
 * @title A simple Raffle contract
 * @author Sharthak18
 * @notice This contract is for a simple raffle system.
 * @dev Implements Chainlink VRFv2.5
 */
contract Raffle is VRFConsumerBaseV2Plus {
    // Errors
    error Raffle__sendMoreToEnterRaffle();
    error Raffle__transferFailed();
    error Raffle__RaffleNotOpen();
    error Raffle__UpkeepNotNeeded(uint256 currentBalance, uint256 numPlayers, uint256 raffleState);

    // type declarations
    enum RaffleState {
        OPEN, // 0
        CALCULATING // 1

    }

    // State Variables
    uint256 private immutable i_entranceFee;
    // @dev The durarion of the lottery in seconds
    uint16 private constant requestConfirmations = 3; // Number of confirmations to wait before fulfilling the request
    uint32 private constant numWords = 1; // Number of random words to request
    uint256 private immutable i_interval;
    bytes32 private immutable i_keyHash;
    uint256 private immutable i_subscriptionId;
    uint32 private immutable i_callbackGasLimit;
    address payable[] private s_players;
    uint256 private s_lastTimeStamp;
    address private s_recentWinner;
    RaffleState private s_raffleState;

    //Events
    event RaffleEntered(address indexed player);
    event WinnerPicked(address indexed winner);
    event RequestedRaffeWinner(uint256 indexed requestId);

    constructor(
        uint256 entranceFee,
        uint256 interval,
        address vrfCoordinator,
        bytes32 gasLane,
        uint256 subscriptionId,
        uint32 callbackGasLimit
    ) VRFConsumerBaseV2Plus(vrfCoordinator) {
        i_entranceFee = entranceFee;
        i_interval = interval;
        i_keyHash = gasLane; // The keyHash is the gas lane used for the VRF request
        i_subscriptionId = subscriptionId; // The subscription ID for the VRF request
        i_callbackGasLimit = callbackGasLimit; // The gas limit for the callback function

        s_lastTimeStamp = block.timestamp; // Initialize the last timestamp to the current block timestamp
        s_raffleState = RaffleState.OPEN; // Initialize the raffle state to OPEN
    }

    function enterRaffle() external payable {
        //reqeuire(msg.value >= i_entranceFee, "Not enough ETH sent!");
        //require(msg.value >= i_entranceFee, sendMoreToEnterRaffle());

        if (msg.value < i_entranceFee) {
            revert Raffle__sendMoreToEnterRaffle();
        }
        if (s_raffleState != RaffleState.OPEN) {
            revert Raffle__RaffleNotOpen(); // Raffle is not open
        }

        s_players.push(payable(msg.sender));

        emit RaffleEntered(msg.sender);
    }

    // When should the winner be picked?

    /**
     * @dev This is the function that Chainlink nodes will call to see if the lottery is
     * redy to have a winner picked.
     * The following should be true in order for upKeepNeeded to be true:
     * 1. The time interval has passed betwween raffle runs.
     * 2. The lottery is in an open state.
     * 3. The contract has ETH.( has players)
     * 4. Implicitly your subscription has LINK.
     * @param - ignored
     * @return upkeepNeeded - true if it's time to restart the lottery
     * @return - ignored
     */
    function checkUpKeep(bytes memory /* checkData */ )
        public
        view
        returns (bool upkeepNeeded, bytes memory /* performData */ )
    {
        bool timeHasPassed = ((block.timestamp - s_lastTimeStamp) >= i_interval);
        bool isOpen = s_raffleState == RaffleState.OPEN;
        bool hasBalance = address(this).balance > 0;
        bool hasPlayers = s_players.length > 0; // Check if there are players in the raffle
        upkeepNeeded = (timeHasPassed && isOpen && hasBalance && hasPlayers); // All conditions must be true for upkeepNeeded to be true
        return (upkeepNeeded, ""); // Return upkeepNeeded and an empty bytes
    }

    function performUpkeep() external {
        // check if enough time has passed

        (bool upkeepNeeded,) = checkUpKeep(""); // Call checkUpKeep to see if upkeep is needed
        if (!upkeepNeeded) {
            revert Raffle__UpkeepNotNeeded(address(this).balance, s_players.length, uint256(s_raffleState));
        }
        s_raffleState = RaffleState.CALCULATING; // Set the raffle state to CALCULATING
        VRFV2PlusClient.RandomWordsRequest memory request = VRFV2PlusClient.RandomWordsRequest({
            keyHash: i_keyHash,
            subId: i_subscriptionId,
            requestConfirmations: requestConfirmations,
            callbackGasLimit: i_callbackGasLimit,
            numWords: numWords,
            extraArgs: VRFV2PlusClient._argsToBytes(
                // Set nativePayment to true to pay for VRF requests with Sepolia ETH instead of LINK
                VRFV2PlusClient.ExtraArgsV1({nativePayment: false})
            )
        });
        uint256 requestId = s_vrfCoordinator.requestRandomWords(request);
        emit RequestedRaffeWinner(requestId); // Emit an event for the requested raffle winner
    }
    // CEI = Check-Effect-Interaction pattern

    function fulfillRandomWords(uint256, /*requestId*/ uint256[] calldata randomWords) internal override {
        // Checks

        // Effects
        uint256 indexOfWinner = randomWords[0] % s_players.length; // Get a random index from the players array
        address payable recentWinner = s_players[indexOfWinner]; // Get the winner's address
        s_recentWinner = recentWinner; // Set the recent winner
        s_raffleState = RaffleState.OPEN; // Set the raffle state back to OPEN
        s_players = new address payable[](0); // Reset the players array for the next raffle
        s_lastTimeStamp = block.timestamp; // Update the last timestamp to the current block timestamp
        emit WinnerPicked(s_recentWinner); // Emit an event for the winner

        // Interactions
        (bool success,) = recentWinner.call{value: address(this).balance}(""); // Transfer the balance to the winner
        if (!success) {
            revert Raffle__transferFailed();
        }
    }

    // Getter functions
    function getEntranceFee() public view returns (uint256) {
        return i_entranceFee;
    }

    function getRaffleState() external view returns (RaffleState) {
        return s_raffleState;
    }

    function getPlayers(uint256 indexOfPlayers) external view returns (address) {
        return s_players[indexOfPlayers];
    }

    function getLastTimeStamp() external view returns (uint256) {
        return s_lastTimeStamp;
    }

    function getRecentWinner() external view returns (address) {
        return s_recentWinner;
    }
}
