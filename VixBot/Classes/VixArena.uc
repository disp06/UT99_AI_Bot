// Single learner derived from the SuperAiBotz design. Only the server writes memory.
class VixArena extends Mutator config(VixMemory);

var float NextBurst, Pressure;
var int RoundBursts;
var config int CareerBursts, PursuitBursts;
var config float Advance[3];
var config int AdvanceSamples[3];

var DeathMatchPlus Match;
var Bot Ace;
var bool bInactive, bDirty, bCounted, bDebug, bSpawnFault;
var float NextTry, NextFlush, NextDecision;
var int Page, RoundKills, RoundDeaths, RoundSamples;
var string Events[6], PreviousAction, Choice;
var config int Matches, WinsVsHuman, LossesVsHuman, Given, Taken, Observations;
var config int Seen[3];
var config float Air[3], Dodge[3], Lateral[3], Rush[3];
// Up to 16 weapons per distance band. Impressions and outcomes are separate.
var config string Keys[48];
var config float Usage[48], Merit[48];

function PostBeginPlay()
{
    local VixArena Other;
    Super.PostBeginPlay();
    Match = DeathMatchPlus(Level.Game);
    bInactive = true;
    if (Level.NetMode == NM_Client || Match == None || Match.bRatedGame)
        return;
    foreach AllActors(class'VixArena', Other)
        if (Other != self && !Other.bInactive)
            return;
    bInactive = false;
    Log("VIX ready for human play", 'VixBot');
    Level.Game.RegisterDamageMutator(self);
    NextFlush = Level.TimeSeconds + 20;
    SetTimer(0.20, true);
}

function RecordEvent(string S)
{
    local int I;
    for (I=5; I>0; I--)
        Events[I] = Events[I-1];
    Events[0] = string(int(Level.TimeSeconds)) $ "s  " $ S;
    if (bDebug)
        Log(Events[0], 'VixBot');
}

function bool IsHumanOpponentCandidate(Pawn P)
{
    return PlayerPawn(P) != None && !P.bDeleteMe && P.bIsPlayer
        && PlayerPawn(P).Player != None && P.PlayerReplicationInfo != None
        && !P.PlayerReplicationInfo.bIsABot && !P.PlayerReplicationInfo.bIsSpectator
        && !P.PlayerReplicationInfo.bWaitingPlayer;
}

function bool IsHumanEnemy(Pawn P)
{
    return Ace != None && !Ace.bDeleteMe && Ace.PlayerReplicationInfo != None
        && IsHumanOpponentCandidate(P) && (!Match.bTeamGame ||
            P.PlayerReplicationInfo.Team != Ace.PlayerReplicationInfo.Team);
}

function Recruit()
{
    local Pawn P;
    local int NewID;
    if (bSpawnFault || Level.TimeSeconds < NextTry)
        return;
    NextTry = Level.TimeSeconds + 3;
    if (Level.NetMode != NM_DedicatedServer || VixDeathMatch(Match) == None)
    {
        if (Match.bRequireReady && Match.CountDown > 0)
            return;
        for (P=Level.PawnList; P!=None; P=P.NextPawn)
            if (IsHumanOpponentCandidate(P))
                break;
        if (P == None || (Match.MaxPlayers > 0 &&
            Match.NumPlayers + Match.NumBots >= Match.MaxPlayers))
            return;
    }

    // SpawnBot assigns CurrentID++ synchronously. Never select by name or rank.
    NewID = Match.CurrentID;
    if (!Match.AddBot())
        return;
    for (P=Level.PawnList; P!=None; P=P.NextPawn)
        if (Bot(P) != None && P.PlayerReplicationInfo != None &&
            P.PlayerReplicationInfo.PlayerID == NewID)
        {
            Ace = Bot(P);
            Match.ChangeName(Ace, "VIX", false);
            Ace.BaseAlertness = 0.8;
            Ace.InitializeSkill(7);
            SetPressure(1);
            NextBurst = Level.TimeSeconds + 0.4;
            Ace.FavoriteWeapon = None;
            if (Level.NetMode == NM_DedicatedServer)
                Log("VIX joined id=" $ NewID @ "bots=" $ Match.NumBots @ "humans=" $ Match.NumPlayers, 'VixBot');
            RecordEvent("Joined as " $ Ace.PlayerReplicationInfo.PlayerName);
            return;
        }
    bSpawnFault = true;
    Log("Custom spawn did not assign expected ID. Recruitment stopped.", 'VixBot');
}

function TouchMemory()
{
    if (!bCounted)
    {
        Matches++;
        bCounted = true;
    }
    bDirty = true;
}

function FlushMemory()
{
    if (bDirty)
    {
        SaveConfig();
        bDirty = false;
        RecordEvent("Profile saved");
    }
    NextFlush = Level.TimeSeconds + 20;
}

function int RangeBand(Pawn P)
{
    local float D;
    D = VSize(P.Location - Ace.Location);
    if (D < 550)
        return 0;
    if (D < 1400)
        return 1;
    return 2;
}

function int FindWeaponSlot(int B, Weapon W, bool bInsert)
{
    local int I, First;
    local string K;
    if (W == None || W.IsA('Translocator') || W.IsA('ImpactHammer'))
        return -1;
    K = string(W.Class);
    First = B*16;
    for (I=First; I<First+16; I++)
    {
        if (Keys[I] ~= K)
            return I;
        if (Keys[I] == "" && bInsert)
        {
            Keys[I] = K;
            return I;
        }
    }
    return -1;
}

function ObserveHuman(PlayerPawn H, int B)
{
    local vector Dir, V;
    local float A, Side, Closing, Flying, Evading;
    local int I, N;
    TouchMemory();
    RoundSamples++;
    Observations++;
    Seen[B]++;
    A = 1.0 / float(Clamp(Seen[B], 1, 120));
    Dir = Ace.Location - H.Location;
    Dir.Z = 0;
    Dir = Normal(Dir);
    V = H.Velocity;
    V.Z = 0;
    Closing = FClamp((V dot Dir) / 400.0, -1, 1);
    Side = FMin(1, VSize(V cross Dir) / 400.0);
    if (H.Physics == PHYS_Falling)
        Flying = 1;
    if (H.DodgeDir == DODGE_Active)
        Evading = 1;
    Air[B] += A * (Flying - Air[B]);
    Dodge[B] += A * (Evading - Dodge[B]);
    Lateral[B] += A * (Side - Lateral[B]);
    // Learn attacking tempo independently of signed rush. Retreat cannot invert it.
    AdvanceSamples[B]++;
    Advance[B] += (FMax(0,Closing) - Advance[B]) / float(Clamp(AdvanceSamples[B],1,120));
    Rush[B] += A * (Closing - Rush[B]);
    N = FindWeaponSlot(B,H.Weapon,true);
    if (N >= 0)
    {
        for (I=B*16; I<B*16+16; I++)
            Usage[I] *= 1-A;
        Usage[N] += A;
    }
}

function SetPressure(int B)
{
    Pressure = 0.80 + 0.20 * FMin(1,AdvanceSamples[B]/40.0) * FClamp(Advance[B],0,1);
    Ace.CombatStyle = Pressure;
    Ace.BaseAggressiveness = Pressure;
    Ace.Aggressiveness = Pressure;
}

// Sweep the body at takeoff and apex height, then probe the floor through
// the landing area. Skip low gravity instead of guessing at long jumps.
function bool ClearBurst(vector Speed)
{
    local vector Box, EndPos, HitPos, HitNorm, Probe, Travel;
    local int I;
    Travel = Speed * (320.0 / -Ace.Region.Zone.ZoneGravity.Z);
    EndPos = Ace.Location + Travel + 42 * Normal(Travel);
    Box.X = Ace.CollisionRadius;
    Box.Y = Box.X;
    Box.Z = Ace.CollisionHeight;
    if (Ace.Trace(HitPos,HitNorm,EndPos,Ace.Location,false,Box) != None)
        return false;
    Box.Z += 9;
    if (Ace.Trace(HitPos,HitNorm,EndPos+vect(0,0,9),Ace.Location+vect(0,0,9),false,Box) != None)
        return false;
    for (I=1; I<=4; I++)
    {
        Probe = Ace.Location + (EndPos-Ace.Location)*(0.25*I);
        if (Ace.Trace(HitPos,HitNorm,Probe-(Ace.CollisionHeight+24)*vect(0,0,1),Probe,false) == None
            || HitNorm.Z < 0.7)
            return false;
    }
    if (Ace.Weapon.bSplashDamage && !Ace.FastTrace(Ace.Enemy.Location,EndPos))
        return false;
    return true;
}

function TryBurst(PlayerPawn H, int B)
{
    local vector Front, Side, Speed, ToEnemy;
    local float Tempo, SignY;
    local bool bPush;
    local int I;
    if (Level.TimeSeconds < NextBurst || Ace.Physics != PHYS_Walking ||
        !Ace.bCanJump || Ace.Weapon == None || Ace.Weapon.IsA('Translocator') ||
        Ace.Region.Zone.bWaterZone || Ace.FootRegion.Zone.bPainZone ||
        Ace.Region.Zone.ZoneGravity.Z > -800 || Mover(Ace.Base) != None)
        return;
    if (!Ace.IsInState('TacticalMove') && !Ace.IsInState('Charging') &&
        !Ace.IsInState('RangedAttack') && !Ace.IsInState('Attacking') &&
        !Ace.IsInState('Hunting'))
        return;
    NextBurst = Level.TimeSeconds + 0.4;
    ToEnemy = H.Location - Ace.Location;
    ToEnemy.Z = 0;
    Front = vector(Ace.Rotation);
    Front.Z = 0;
    Front = Normal(Front);
    Side = vect(0,0,1) cross Front;
    if ((Front dot Normal(ToEnemy)) < 0.70)
        return;
    Tempo = FMin(1,Seen[B]/40.0) * FClamp(4*Dodge[B]+0.4*Lateral[B],0,1);
    bPush = B > 0 && VSize(ToEnemy) > 550 && FRand() < Pressure - 0.18*Tempo;
    if (!bPush)
        I = 1;
    SignY = 1;
    if (FRand() < 0.5)
        SignY = -1;
    while (I < 3)
    {
        if (bPush)
            Speed = 1.5*Ace.GroundSpeed*Front + (Ace.Velocity dot Side)*Side;
        else
            Speed = SignY*1.5*Ace.GroundSpeed*Side + (Ace.Velocity dot Front)*Front;
        if (ClearBurst(Speed))
        {
            Ace.SetFall();
            if (bPush && Ace.HasAnim('DodgeF'))
                Ace.TweenAnim('DodgeF',0.25);
            else
                Ace.PlayDodge(SignY < 0);
            Speed.Z = 160;
            Ace.Velocity = Speed;
            Ace.PlaySound(Ace.JumpSound,SLOT_Talk,1.0,true,800,1.0);
            Ace.SetPhysics(PHYS_Falling);
            Ace.GotoState('FallingState','Ducking');
            NextBurst = Level.TimeSeconds + 1.55 + 0.55*FRand() - 0.55*Tempo;
            RoundBursts++;
            CareerBursts++;
            if (bPush)
            {
                PursuitBursts++;
                RecordEvent("Dodge forward / " $ RangeLabel(B));
            }
            else if (SignY < 0)
                RecordEvent("Dodge left / " $ RangeLabel(B));
            else
                RecordEvent("Dodge right / " $ RangeLabel(B));
            return;
        }
        if (!bPush)
            SignY *= -1;
        I++;
        bPush = false;
    }
}

function ApplyHabits(int B)
{
    local Inventory Item;
    local class<Weapon> Preferred;
    local float Best, Rating, Trust;
    local int I;
    Trust = FMin(1, Seen[B]/40.0);
    Ace.bJumpy = Trust * Air[B] > 0.18;
    Ace.StrafingAbility = 0.8 + Trust * FMin(0.2, 0.25*Lateral[B] + Dodge[B]);
    SetPressure(B);
    Best = 0.10;
    for (Item=Ace.Inventory; Item!=None; Item=Item.Inventory)
        if (Weapon(Item) != None && Weapon(Item).AmmoType != None &&
            Weapon(Item).AmmoType.AmmoAmount > 0)
        {
            I = FindWeaponSlot(B, Weapon(Item), false);
            if (I >= 0)
            {
                Rating = 0.45 * Trust * Usage[I] + Merit[I];
                if (Rating > Best)
                {
                    Best = Rating;
                    Preferred = Weapon(Item).Class;
                }
            }
        }
    if (Preferred != Ace.FavoriteWeapon)
    {
        Ace.FavoriteWeapon = Preferred;
        RecordEvent("Preference " $ string(Preferred));
        if (Preferred != None && Ace.PendingWeapon == None && Ace.Weapon != None &&
            !Ace.Weapon.IsA('Translocator') && Ace.bFire == 0 && Ace.bAltFire == 0)
            Ace.SwitchToBestWeapon();
    }
}

function Timer()
{
    local int B;
    local string Action;
    if (bInactive)
        return;
    if (Match.bGameEnded)
    {
        FlushMemory();
        SetTimer(0,false);
        return;
    }
    if (Level.NetMode != NM_DedicatedServer && !bHUDMutator)
        RegisterHUDMutator();
    if (Level.TimeSeconds >= NextFlush)
        FlushMemory();
    if (Ace == None || Ace.bDeleteMe)
    {
        Ace = None;
        Recruit();
        return;
    }
    if (Ace.bNovice || Ace.Skill != 3)
        Ace.InitializeSkill(7);
    Ace.Accuracy = 1;
    Ace.BaseAlertness = 0.8;
    Action = string(Ace.GetStateName()) @ string(Ace.Weapon);
    if (Action != PreviousAction)
    {
        RecordEvent(Action);
        PreviousAction = Action;
    }
    Choice = "Watching for human contact";
    if (Ace.Health <= 0 || !IsHumanEnemy(Ace.Enemy) || Ace.Enemy.Health <= 0 ||
        !Ace.LineOfSightTo(Ace.Enemy))
        return;
    B = RangeBand(Ace.Enemy);
    ObserveHuman(PlayerPawn(Ace.Enemy), B);
    if (Level.TimeSeconds >= NextDecision)
    {
        ApplyHabits(B);
        NextDecision = Level.TimeSeconds + 1;
    }
    TryBurst(PlayerPawn(Ace.Enemy), B);
    Choice = RangeLabel(B) @ "vs" @ Ace.Enemy.PlayerReplicationInfo.PlayerName;
}

function Pawn DuelOpponent(Pawn A, Pawn B)
{
    if (bInactive || Ace == None)
        return None;
    if (A == Ace && IsHumanEnemy(B))
        return B;
    if (B == Ace && IsHumanEnemy(A))
        return A;
    return None;
}

function MutatorTakeDamage(out int ActualDamage, Pawn Victim, Pawn InstigatedBy,
    out vector HitLocation, out vector Momentum, name DamageType)
{
    if (NextDamageMutator != None)
        NextDamageMutator.MutatorTakeDamage(ActualDamage,Victim,InstigatedBy,HitLocation,Momentum,DamageType);
    if (ActualDamage <= 0 || DuelOpponent(Victim,InstigatedBy) == None || Match.bGameEnded)
        return;
    TouchMemory();
    if (Victim == Ace)
        Taken += ActualDamage;
    else
        Given += ActualDamage;
    if (bDebug)
        RecordEvent(string(DamageType) @ ActualDamage @ "to" @ Victim.PlayerReplicationInfo.PlayerName);
}

function ScoreKill(Pawn Killer, Pawn Other)
{
    local Pawn H;
    local int I;
    local float Reward;
    H = DuelOpponent(Killer,Other);
    if (H != None)
    {
        TouchMemory();
        if (Killer == Ace)
        {
            RoundKills++;
            WinsVsHuman++;
            Reward = 1;
            RecordEvent("Frag against " $ H.PlayerReplicationInfo.PlayerName);
        }
        else
        {
            RoundDeaths++;
            LossesVsHuman++;
            Reward = -1;
            RecordEvent("Lost to " $ H.PlayerReplicationInfo.PlayerName);
        }
        I = FindWeaponSlot(RangeBand(H),Ace.Weapon,true);
        if (I >= 0)
            Merit[I] = FClamp(0.85*Merit[I] + 0.15*Reward, -1, 1);
        FlushMemory();
    }
    Super.ScoreKill(Killer,Other);
}

function bool HandleEndGame()
{
    FlushMemory();
    return Super.HandleEndGame();
}

function Destroyed()
{
    FlushMemory();
    Super.Destroyed();
}

function string RangeLabel(int B)
{
    if (B == 0)
        return "Close";
    if (B == 1)
        return "Mid";
    return "Long";
}

function string Popular(int B)
{
    local int I;
    local float Best;
    local string Result;
    Result = "-";
    for (I=B*16; I<B*16+16; I++)
        if (Usage[I] > Best)
        {
            Best = Usage[I];
            Result = Keys[I];
        }
    return Result;
}

function string MenuRow(int Tab, int I)
{
    local int B;
    if (Tab == 1)
    {
        switch (I)
        {
            case 0: return "01   /   HUMAN DUELS";
            case 1:
                if (Ace == None)
                    return "Waiting for a player and an open slot";
                return Ace.PlayerReplicationInfo.PlayerName @ "/ Godlike" @ Choice;
            case 2: return "K/D " $ RoundKills $ "/" $ RoundDeaths @ " Dodges " $ RoundBursts $ " / " $ CareerBursts;
            case 3: return "Career        K / D     " $ WinsVsHuman $ " / " $ LossesVsHuman;
            case 4: return "Damage out / in    " $ Given $ " / " $ Taken;
            case 5: return "Matches " $ Matches @ " / Attack " $ int(Pressure*100) $ "%";
            case 6: return "Samples now / all    " $ RoundSamples $ " / " $ Observations;
            case 7:
                if (Ace != None)
                    return "Preference    " $ string(Ace.FavoriteWeapon);
                return "VIX offline";
        }
    }
    if (Tab == 2)
    {
        if (I == 0)
            return "02   /   HUMAN HABITS";
        if (I == 1)
            return "Range    Air    Dodge    Strafe    Rush";
        B = (I-2)/2;
        if (I % 2 == 0)
            return RangeLabel(B) @ "   " @ int(Air[B]*100) $ "%    " $
                int(Dodge[B]*100) $ "%    " $ int(Lateral[B]*100) $ "%    " $
                int(Rush[B]*100) $ "%";
        return "  " $ Seen[B] @ "samples /" @ Popular(B);
    }
    if (I == 0)
        return "03   /   LIVE TRACE";
    if (I == 1)
        return Choice;
    return Events[I-2];
}

function Mutate(string MutateString, PlayerPawn Sender)
{
    local int I, Tab;
    local bool bLocal;
    if (!bInactive && Sender != None)
    {
        bLocal = Level.NetMode == NM_Standalone || Viewport(Sender.Player) != None;
        if (MutateString ~= "vix")
            Tab = 1;
        if (MutateString ~= "vix habits")
            Tab = 2;
        if (MutateString ~= "vix status")
        {
            Sender.ClientMessage("VIX bots=" $ Match.NumBots @ "humans=" $ Match.NumPlayers @ "samples=" $ Observations);
            if (Ace != None && Ace.PlayerReplicationInfo != None)
                Sender.ClientMessage("VIX id=" $ Ace.PlayerReplicationInfo.PlayerID @ "state=" $ Ace.GetStateName());
        }
        if ((bLocal || Sender.bAdmin) && (MutateString ~= "vix debug"))
        {
            bDebug = !bDebug;
            RecordEvent("Trace " $ string(bDebug));
            if (bDebug)
                Tab = 3;
            else
                Page = 0;
            Sender.ClientMessage("VIX trace " $ string(bDebug));
        }
        if (bLocal && (MutateString ~= "vix off"))
            Page = 0;
        if (Tab > 0)
        {
            if (bLocal)
            {
                if (MutateString ~= "vix")
                    Page = (Page+1) % 3;
                else
                    Page = Tab;
            }
            else
                for (I=0; I<8; I++)
                    Sender.ClientMessage(MenuRow(Tab,I));
        }
    }
    Super.Mutate(MutateString,Sender);
}

simulated function PostRender(Canvas C)
{
    local font F;
    local color Ink;
    local byte StyleBefore;
    local bool CenterBefore;
    local float X, Y, W, H, OldX, OldY;
    local int I;
    if (Page > 0 && C != None && C.Viewport != None && C.Viewport.Actor != None)
    {
        F = C.Font;
        Ink = C.DrawColor;
        StyleBefore = C.Style;
        CenterBefore = C.bCenter;
        OldX = C.CurX;
        OldY = C.CurY;
        C.Font = C.SmallFont;
        if (ChallengeHUD(C.Viewport.Actor.myHUD) != None &&
            ChallengeHUD(C.Viewport.Actor.myHUD).MyFonts != None)
            C.Font = ChallengeHUD(C.Viewport.Actor.myHUD).MyFonts.GetSmallFont(C.ClipX);
        C.Style = ERenderStyle.STY_Normal;
        C.bCenter = false;
        C.StrLen("M", W, H);
        H = FMax(12,H+4);
        W = FMin(46*W,C.ClipX-20);
        X = 0.5*(C.ClipX-W);
        Y = FMax(5,(C.ClipY-11*H)*0.45);
        C.DrawColor.R = 8;
        C.DrawColor.G = 18;
        C.DrawColor.B = 29;
        C.SetPos(X,Y);
        C.DrawTile(Texture'BlackTexture', W,11*H,0,0,1,1);
        for (I=0; I<9; I++)
        {
            C.DrawColor.R = 225;
            C.DrawColor.G = 238;
            C.DrawColor.B = 245;
            if (I == 0 || I == 8)
                C.DrawColor.R = 45;
            C.SetPos(X+10,Y+H*(I+0.7));
            if (I == 8)
                C.DrawText("mutate vix   /   next or close",false);
            else
                C.DrawText(MenuRow(Page,I),false);
        }
        C.Font = F;
        C.DrawColor = Ink;
        C.Style = StyleBefore;
        C.bCenter = CenterBefore;
        C.SetPos(OldX,OldY);
    }
    if (NextHUDMutator != None)
        NextHUDMutator.PostRender(C);
}

defaultproperties
{
    bAddToPackageMap=False
    bHidden=True
    RemoteRole=ROLE_None
}
