// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

contract JobEscrow {
    enum JobStatus {
        Created,
        Funded,
        Submitted,
        Approved,
        Disputed,
        ResolvedToClient,
        ResolvedToFreelancer
    }

    struct Job {
        address client;
        address freelancer;
        uint256 amount;
        JobStatus status;
        string metadataHash;
        string proofUri;
    }

    struct SpendProposal {
        address proposer;
        address recipient;
        uint256 amount;
        uint256 yesVotes;
        uint256 noVotes;
        uint256 deadline;
        bool executed;
        string purposeHash;
    }

    address public admin;
    uint256 private _nextJobId = 1;
    uint256 private _nextProposalId = 1;
    uint256 public totalEscrowLocked;
    uint256 public daoTreasuryBalance;

    uint256 public constant DEFAULT_DISPUTE_VOTE_DURATION = 3 days;
    uint256 public constant DEFAULT_SPEND_VOTE_DURATION = 3 days;

    mapping(uint256 => Job) private _jobs;
    mapping(address => uint256) public successfulJobs;

    mapping(address => bool) public isJuror;
    uint256 public jurorCount;
    mapping(uint256 => uint256) public disputeDeadline;
    mapping(uint256 => uint256) public disputeVotesClient;
    mapping(uint256 => uint256) public disputeVotesFreelancer;
    mapping(uint256 => mapping(address => bool)) public hasVotedDispute;

    mapping(address => bool) public isCredentialIssuer;
    mapping(address => mapping(bytes32 => bool)) private _credentialRegistry;

    mapping(uint256 => SpendProposal) private _spendProposals;
    mapping(uint256 => mapping(address => bool)) public hasVotedSpendProposal;

    bool private _entered;

    event JobCreated(uint256 jobId, address client);
    event JobFunded(uint256 jobId, uint256 amount);
    event WorkSubmitted(uint256 jobId, string proofUri);
    event WorkApproved(uint256 jobId, address freelancer, uint256 amount);

    event JurorAdded(address juror);
    event JurorRemoved(address juror);
    event DisputeRaised(uint256 jobId, uint256 votingDeadline);
    event DisputeVoted(uint256 jobId, address juror, bool releaseToFreelancer);
    event DisputeFinalized(uint256 jobId, JobStatus finalStatus);

    event CredentialIssuerUpdated(address issuer, bool allowed);
    event CredentialSet(address user, bytes32 credentialHash, bool valid);

    event DonationReceived(address donor, uint256 amount);
    event SpendProposalCreated(uint256 proposalId, address proposer, address recipient, uint256 amount);
    event SpendProposalVoted(uint256 proposalId, address juror, bool support);
    event SpendProposalExecuted(uint256 proposalId, address recipient, uint256 amount);

    modifier onlyAdmin() {
        require(msg.sender == admin, "Only admin");
        _;
    }

    modifier onlyJuror() {
        require(isJuror[msg.sender], "Only juror");
        _;
    }

    modifier nonReentrant() {
        require(!_entered, "Reentrancy blocked");
        _entered = true;
        _;
        _entered = false;
    }

    constructor() {
        admin = msg.sender;
        isJuror[msg.sender] = true;
        jurorCount = 1;
        isCredentialIssuer[msg.sender] = true;
    }

    receive() external payable {
        daoTreasuryBalance += msg.value;
        emit DonationReceived(msg.sender, msg.value);
    }

    function createJob(address freelancer, string calldata metadataHash) external returns (uint256) {
        require(freelancer != address(0), "Invalid freelancer");

        uint256 jobId = _nextJobId;
        _nextJobId++;

        _jobs[jobId] = Job({
            client: msg.sender,
            freelancer: freelancer,
            amount: 0,
            status: JobStatus.Created,
            metadataHash: metadataHash,
            proofUri: ""
        });

        emit JobCreated(jobId, msg.sender);
        return jobId;
    }

    function fundJob(uint256 jobId) external payable {
        Job storage job = _jobs[jobId];

        require(job.client != address(0), "Job not found");
        require(msg.sender == job.client, "Only client");
        require(job.status == JobStatus.Created, "Invalid status");
        require(msg.value > 0, "No funds sent");

        job.amount = msg.value;
        job.status = JobStatus.Funded;
        totalEscrowLocked += msg.value;

        emit JobFunded(jobId, msg.value);
    }

    function submitWork(uint256 jobId, string calldata proofUri) external {
        Job storage job = _jobs[jobId];

        require(job.client != address(0), "Job not found");
        require(msg.sender == job.freelancer, "Only freelancer");
        require(job.status == JobStatus.Funded, "Invalid status");

        job.proofUri = proofUri;
        job.status = JobStatus.Submitted;

        emit WorkSubmitted(jobId, proofUri);
    }

    function approveWork(uint256 jobId) external nonReentrant {
        Job storage job = _jobs[jobId];

        require(job.client != address(0), "Job not found");
        require(msg.sender == job.client, "Only client");
        require(job.status == JobStatus.Submitted, "Invalid status");

        job.status = JobStatus.Approved;

        uint256 payout = _releaseToFreelancer(jobId);
        successfulJobs[job.freelancer] += 1;

        emit WorkApproved(jobId, job.freelancer, payout);
    }

    function raiseDispute(uint256 jobId) external {
        Job storage job = _jobs[jobId];

        require(job.client != address(0), "Job not found");
        require(msg.sender == job.client || msg.sender == job.freelancer, "Only participant");
        require(job.status == JobStatus.Funded || job.status == JobStatus.Submitted, "Invalid status");

        job.status = JobStatus.Disputed;
        disputeDeadline[jobId] = block.timestamp + DEFAULT_DISPUTE_VOTE_DURATION;

        emit DisputeRaised(jobId, disputeDeadline[jobId]);
    }

    function voteDispute(uint256 jobId, bool releaseToFreelancer) external onlyJuror {
        Job storage job = _jobs[jobId];

        require(job.status == JobStatus.Disputed, "Not disputed");
        require(block.timestamp < disputeDeadline[jobId], "Voting ended");
        require(!hasVotedDispute[jobId][msg.sender], "Already voted");

        hasVotedDispute[jobId][msg.sender] = true;

        if (releaseToFreelancer) {
            disputeVotesFreelancer[jobId] += 1;
        } else {
            disputeVotesClient[jobId] += 1;
        }

        emit DisputeVoted(jobId, msg.sender, releaseToFreelancer);
    }

    function finalizeDispute(uint256 jobId) external nonReentrant {
        Job storage job = _jobs[jobId];

        require(job.status == JobStatus.Disputed, "Not disputed");
        require(block.timestamp >= disputeDeadline[jobId], "Voting active");

        if (disputeVotesFreelancer[jobId] > disputeVotesClient[jobId]) {
            job.status = JobStatus.ResolvedToFreelancer;
            _releaseToFreelancer(jobId);
            successfulJobs[job.freelancer] += 1;
        } else {
            job.status = JobStatus.ResolvedToClient;
            _refundClient(jobId);
        }

        emit DisputeFinalized(jobId, job.status);
    }

    function addJuror(address juror) external onlyAdmin {
        require(juror != address(0), "Invalid juror");
        require(!isJuror[juror], "Already juror");

        isJuror[juror] = true;
        jurorCount += 1;

        emit JurorAdded(juror);
    }

    function removeJuror(address juror) external onlyAdmin {
        require(isJuror[juror], "Not juror");
        require(jurorCount > 1, "Keep one juror");

        isJuror[juror] = false;
        jurorCount -= 1;

        emit JurorRemoved(juror);
    }

    function setCredentialIssuer(address issuer, bool allowed) external onlyAdmin {
        require(issuer != address(0), "Invalid issuer");
        isCredentialIssuer[issuer] = allowed;

        emit CredentialIssuerUpdated(issuer, allowed);
    }

    function setCredential(address user, string calldata credentialHash, bool valid) external {
        require(isCredentialIssuer[msg.sender], "Only issuer");
        require(user != address(0), "Invalid user");

        bytes32 hash = keccak256(bytes(credentialHash));
        _credentialRegistry[user][hash] = valid;

        emit CredentialSet(user, hash, valid);
    }

    function hasCredential(address user, string calldata credentialHash) external view returns (bool) {
        return _credentialRegistry[user][keccak256(bytes(credentialHash))];
    }

    function getReputation(address freelancer) external view returns (uint256) {
        return successfulJobs[freelancer];
    }

    function canAccessJob(address freelancer, uint256 minSuccessfulJobs) external view returns (bool) {
        return successfulJobs[freelancer] >= minSuccessfulJobs;
    }

    function donate() external payable {
        require(msg.value > 0, "No donation");

        daoTreasuryBalance += msg.value;
        emit DonationReceived(msg.sender, msg.value);
    }

    function createSpendProposal(
        address recipient,
        uint256 amount,
        string calldata purposeHash,
        uint256 customDuration
    ) external onlyJuror returns (uint256) {
        require(recipient != address(0), "Invalid recipient");
        require(amount > 0, "Invalid amount");
        require(amount <= daoTreasuryBalance, "Insufficient treasury");

        uint256 proposalId = _nextProposalId;
        _nextProposalId++;

        uint256 duration = customDuration == 0 ? DEFAULT_SPEND_VOTE_DURATION : customDuration;

        _spendProposals[proposalId] = SpendProposal({
            proposer: msg.sender,
            recipient: recipient,
            amount: amount,
            yesVotes: 0,
            noVotes: 0,
            deadline: block.timestamp + duration,
            executed: false,
            purposeHash: purposeHash
        });

        emit SpendProposalCreated(proposalId, msg.sender, recipient, amount);
        return proposalId;
    }

    function voteSpendProposal(uint256 proposalId, bool support) external onlyJuror {
        SpendProposal storage proposal = _spendProposals[proposalId];

        require(proposal.proposer != address(0), "Proposal not found");
        require(block.timestamp < proposal.deadline, "Voting ended");
        require(!hasVotedSpendProposal[proposalId][msg.sender], "Already voted");

        hasVotedSpendProposal[proposalId][msg.sender] = true;

        if (support) {
            proposal.yesVotes += 1;
        } else {
            proposal.noVotes += 1;
        }

        emit SpendProposalVoted(proposalId, msg.sender, support);
    }

    function executeSpendProposal(uint256 proposalId) external nonReentrant {
        SpendProposal storage proposal = _spendProposals[proposalId];

        require(proposal.proposer != address(0), "Proposal not found");
        require(!proposal.executed, "Already executed");
        require(block.timestamp >= proposal.deadline, "Voting active");
        require(proposal.yesVotes > proposal.noVotes, "Proposal rejected");
        require(proposal.amount <= daoTreasuryBalance, "Treasury moved");

        proposal.executed = true;
        daoTreasuryBalance -= proposal.amount;

        (bool sent, ) = payable(proposal.recipient).call{value: proposal.amount}("");
        require(sent, "Transfer failed");

        emit SpendProposalExecuted(proposalId, proposal.recipient, proposal.amount);
    }

    function getSpendProposal(uint256 proposalId)
        external
        view
        returns (address, address, uint256, uint256, uint256, uint256, bool, string memory)
    {
        SpendProposal storage proposal = _spendProposals[proposalId];
        require(proposal.proposer != address(0), "Proposal not found");

        return (
            proposal.proposer,
            proposal.recipient,
            proposal.amount,
            proposal.yesVotes,
            proposal.noVotes,
            proposal.deadline,
            proposal.executed,
            proposal.purposeHash
        );
    }

    function _releaseToFreelancer(uint256 jobId) private returns (uint256) {
        Job storage job = _jobs[jobId];

        uint256 payout = job.amount;
        totalEscrowLocked -= payout;
        job.amount = 0;

        (bool sent, ) = payable(job.freelancer).call{value: payout}("");
        require(sent, "Transfer failed");

        return payout;
    }

    function _refundClient(uint256 jobId) private {
        Job storage job = _jobs[jobId];

        uint256 refundAmount = job.amount;
        totalEscrowLocked -= refundAmount;
        job.amount = 0;

        (bool sent, ) = payable(job.client).call{value: refundAmount}("");
        require(sent, "Transfer failed");
    }

    function getJob(uint256 jobId)
        external
        view
        returns (address, address, uint256, uint8, string memory)
    {
        Job storage job = _jobs[jobId];
        require(job.client != address(0), "Job not found");

        return (
            job.client,
            job.freelancer,
            job.amount,
            uint8(job.status),
            job.metadataHash
        );
    }

    function getJobProof(uint256 jobId) external view returns (string memory) {
        Job storage job = _jobs[jobId];
        require(job.client != address(0), "Job not found");
        return job.proofUri;
    }
}
