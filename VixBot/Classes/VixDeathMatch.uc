// Server policy for dedicated VIX duels. The stock game would retire a
// bot on death whenever NumPlayers + NumBots exceeds MinPlayers.
class VixDeathMatch extends DeathMatchPlus;

function bool NeedPlayers()
{
    return false;
}

function bool TooManyBots()
{
    return false;
}

function bool AddBot()
{
    if (NumBots > 0 || bGameEnded)
        return false;
    return Super.AddBot();
}

function PostBeginPlay()
{
    Super.PostBeginPlay();
    MinPlayers = 0;
    RemainingBots = 0;
    NetWait = 2;
    Log("VIX dedicated deathmatch ready", 'VixBot');
}
