// Single learner derived from the SuperAiBotz design. Only the server writes memory.
class VixArena extends Mutator config(VixMemory);

var bool bInBurst, bWithdraw, bPress, bFreeMap;
var vector TravelDir, AimPoint;
var PlayerPawn SeenTarget;
var Inventory Loot;
var UT_ShieldBelt BeltGoal;
var bool bCheckBelt;
var float BeltUntil;
var int BeltStuck, TrailCount, TrailSlot, BeltWins;
var string BeltState;
var vector LastBeltPos, BeltHeading, BeltTrail[10];
var float AimUntil, WalkUntil, SwitchAt, ScanAt, StrafeSign, Tempo, LastLaunch, PeakLaunch;
var config int RetreatBursts;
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
    bFreeMap = InStr(Caps(string(Level)), "CODEX_WO_WAYPT") >= 0;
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
            ArmBeltRun();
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

// Sweep a short corridor, including floor support. Leave doors and lifts
// to stock physics. Sample the center floor separately to reject gaps.
function bool Lane(vector Travel, bool bAir)
{
    local vector Box, EndPos, HitPos, HitNorm, Probe, StartPos;
    local int I;
    StartPos = Ace.Location + vect(0,0,3);
    EndPos = StartPos + Travel;
    Box.X = Ace.CollisionRadius;
    Box.Y = Box.X;
    Box.Z = Ace.CollisionHeight - 2;
    if (bAir)
    {
        Box.Z += 8;
        StartPos.Z += 8;
        EndPos.Z += 8;
    }
    if (Ace.Trace(HitPos,HitNorm,EndPos,StartPos,false,Box) != None)
        return false;
    for (I=1; I<=4; I++)
    {
        Probe = Ace.Location + Travel*(0.25*I);
        if (Ace.Trace(HitPos,HitNorm,Probe-(Ace.CollisionHeight+26)*vect(0,0,1),Probe,false) == None
            || HitNorm.Z < 0.7)
            return false;
    }
    return true;
}

function vector Flat(vector V)
{
    V.Z = 0;
    return V;
}

function ArmBeltRun()
{
    bCheckBelt = true;
    BeltGoal = None;
    BeltState = "checking";
    Loot = None;
    WalkUntil = 0;
    ScanAt = 0;
    bInBurst = false;
    SeenTarget = None;
    StrafeSign = 1;
}

// RestartPlayer calls this through AddDefaultInventory on each new life.
function ModifyPlayer(Pawn Other)
{
    Super.ModifyPlayer(Other);
    if (!bInactive && Ace != None && Other == Ace)
        ArmBeltRun();
}

function bool BeltAvailable(Inventory It)
{
    return It != None && !It.bDeleteMe && It.Owner == None &&
        !It.bHidden && It.IsInState('Pickup');
}

function EndBeltRun(string Why)
{
    BeltGoal = None;
    BeltState = Why;
    WalkUntil = 0;
    ScanAt = 0;
    RecordEvent("Shield Belt " $ Why);
}

function SelectBelt()
{
    local UT_ShieldBelt It;
    local float D, Best;
    bCheckBelt = false;
    Best = 1000000;
    foreach AllActors(class'UT_ShieldBelt',It)
        if (BeltAvailable(It) && It.BotDesireability(Ace)>0)
        {
            D = VSize(It.Location-Ace.Location);
            if (D < Best)
            {
                BeltGoal = It;
                Best = D;
            }
        }
    if (BeltGoal == None)
    {
        EndBeltRun("unavailable");
        return;
    }
    BeltUntil = Level.TimeSeconds + 9;
    BeltState = "pursuing";
    BeltHeading = vect(0,0,0);
    LastBeltPos = Ace.Location;
    BeltStuck = 0;
    TrailCount = 0;
    TrailSlot = 0;
    RecordEvent("Spawn priority: Shield Belt");
}

// Probe temporary headings around walls. No path nodes, stored routes or
// scheduled visits. Penalize recently traversed ground to escape corners.
function bool BeltStep()
{
    local rotator R;
    local vector Delta, Dir, Probe, FloorPos, FloorNorm, BestDir;
    local int I, J;
    local float Score, Best, Length;
    Delta = BeltGoal.Location-Ace.Location;
    if (Ace.ActorReachable(BeltGoal) && Abs(Delta.Z)<80)
    {
        BeltHeading = Normal(Flat(Delta));
        return true;
    }
    R = rotator(Flat(Delta));
    Best = -100000;
    for (I=0; I<12; I++)
    {
        Dir = vector(R);
        R.Yaw += 5461;
        Length = 176;
        if (!Ace.FastTrace(Ace.Location+Dir*Length,Ace.Location))
            Length = 84;
        Probe = Ace.Location+Dir*Length;
        if (Ace.Trace(FloorPos,FloorNorm,Probe-vect(0,0,145),
            Probe+vect(0,0,80),false)==None || FloorNorm.Z<0.7)
            continue;
        FloorPos.Z += Ace.CollisionHeight+2;
        if (FloorPos.Z-Ace.Location.Z>75 || !Ace.PointReachable(FloorPos))
            continue;
        Score = VSize(Delta)-VSize(BeltGoal.Location-FloorPos)
              + 0.65*(Abs(Delta.Z)-Abs(BeltGoal.Location.Z-FloorPos.Z))
              + 52*(Dir dot BeltHeading);
        for (J=0; J<TrailCount; J++)
            Score -= FMax(0,205-VSize(FloorPos-BeltTrail[J]))*1.6;
        if (Score>Best)
        {
            Best = Score;
            BestDir = Dir;
        }
    }
    BeltHeading = BestDir;
    return Best > -100000;
}

function bool PursueBelt()
{
    if (Ace.Health<=0 || Ace.IsInState('Dying') || Ace.bHidden)
        return false;
    if (bCheckBelt)
        SelectBelt();
    if (BeltGoal == None && BeltState != "pursuing")
        return false;
    if (Ace.FindInventoryType(class'UT_ShieldBelt') != None)
    {
        BeltWins++;
        EndBeltRun("secured");
        return false;
    }
    if (!BeltAvailable(BeltGoal))
    {
        EndBeltRun("taken");
        return false;
    }
    if (Level.TimeSeconds >= BeltUntil || BeltStuck>=7)
    {
        EndBeltRun("route blocked or timed out");
        return false;
    }
    if (Ace.Physics == PHYS_Walking && Mover(Ace.Base)==None)
    {
        if (VSize(Ace.Location-LastBeltPos)<14)
            BeltStuck++;
        else
            BeltStuck = 0;
        LastBeltPos = Ace.Location;
        BeltTrail[TrailSlot] = Ace.Location;
        TrailSlot = (TrailSlot+1)%10;
        TrailCount = Min(10,TrailCount+1);
        if (!BeltStep())
        {
            EndBeltRun("no safe direction");
            return false;
        }
        TravelDir = BeltHeading;
        WalkUntil = Level.TimeSeconds+0.26;
        Ace.Destination = Ace.Location+TravelDir*150;
    }
    Choice = "Spawn: Shield Belt";
    return true;
}

function ScanLoot(bool bFight)
{
    local Inventory It, BestItem;
    local float D, Value, Best, Radius;
    if (Loot != None && (Loot.bHidden || Loot.Owner != None || Loot.bDeleteMe))
        Loot = None;
    if (Level.TimeSeconds < ScanAt)
        return;
    ScanAt = Level.TimeSeconds + 0.38 + 0.12*FRand();
    Radius = 1200;
    if (bFight)
        Radius = 540;
    foreach Ace.VisibleCollidingActors(class'Inventory',It,Radius)
    {
        if (It.bHidden || It.Owner != None || !It.IsInState('Pickup') ||
            Abs(It.Location.Z-Ace.Location.Z) > 60)
            continue;
        D = VSize(It.Location-Ace.Location);
        Value = It.BotDesireability(Ace);
        if (Value <= 0 || D < 12)
            continue;
        if (It.bIsAnArmor || (Ace.Health < 75 && It.IsA('TournamentHealth')))
            Value *= 2.4;
        if (Weapon(It) != None && (Ace.Weapon == None || Ace.Weapon.AIRating < 0.5))
            Value *= 2;
        Value *= (0.85+0.3*FRand())/(140+D);
        if (Value > Best && Ace.ActorReachable(It))
        {
            Best = Value;
            BestItem = It;
        }
    }
    if (BestItem != None && BestItem != Loot)
        RecordEvent("Item " $ BestItem.Class.Name);
    Loot = BestItem;
}

// Use changing local headings when neither a target nor an item is in sight.
function Explore()
{
    local int I;
    local vector Heading;
    local rotator R;
    if (!bFreeMap || !Ace.IsInState('Roaming'))
        return;
    ScanLoot(false);
    if (Loot != None)
    {
        Heading = Normal(Flat(Loot.Location-Ace.Location));
        if (Lane(Heading*FMin(115,VSize(Loot.Location-Ace.Location)),false))
        {
            TravelDir = Heading;
            WalkUntil = Level.TimeSeconds + 0.30;
            return;
        }
    }
    if (Level.TimeSeconds < WalkUntil && VSize(Ace.Velocity)>65 &&
        Lane(TravelDir*125,false))
        return;
    R = Ace.Rotation;
    R.Pitch = 0;
    for (I=0; I<8; I++)
    {
        R.Yaw += 8192 + Rand(4096);
        Heading = vector(R);
        if (Lane(Heading*165,false))
        {
            TravelDir = Heading;
            WalkUntil = Level.TimeSeconds + 0.55 + FRand()*0.8;
            return;
        }
    }
    WalkUntil = 0;
}

function PlanFight(PlayerPawn H, int B)
{
    local vector Front, Side, ToLoot, Want;
    local float D;
    Front = Normal(Flat(H.Location-Ace.Location));
    D = VSize(Flat(H.Location-Ace.Location));
    if (D < 1)
        return;
    Side = vect(0,0,1) cross Front;
    ScanLoot(true);
    if (Level.TimeSeconds >= SwitchAt)
    {
        StrafeSign = 1;
        if (FRand()<0.5)
            StrafeSign = -1;
        SwitchAt = Level.TimeSeconds + 0.50 + FRand()*0.75;
    }
    bWithdraw = D < 230 || (D < 650 && Ace.Health < 40) ||
        (D < 380 && Ace.Weapon != None && Ace.Weapon.bSplashDamage);
    bPress = !bWithdraw && D > 490 && FRand() < Pressure;
    Want = StrafeSign*Side;
    if (bWithdraw)
        Want -= 0.45*Front;
    else if (bPress)
        Want += 0.38*Front;
    if (Loot != None)
    {
        ToLoot = Normal(Flat(Loot.Location-Ace.Location));
        if (!bWithdraw || (ToLoot dot Front) < 0.25)
        {
            Want = ToLoot;
            if ((ToLoot dot Side) < 0)
                StrafeSign = -1;
            else
                StrafeSign = 1;
            if (VSize(Loot.Location-Ace.Location)<175)
                NextBurst = FMax(NextBurst,Level.TimeSeconds+0.22);
        }
    }
    Want = Normal(Want);
    if (!Lane(Want*130,false))
    {
        StrafeSign *= -1;
        Want = StrafeSign*Side;
        if (!Lane(Want*130,false))
            Want = vect(0,0,0);
    }
    TravelDir = Want;
    WalkUntil = Level.TimeSeconds + 0.26;
    SeenTarget = H;
    AimPoint = H.Location;
    AimUntil = WalkUntil;
    Tempo = FMin(1,Seen[B]/40.0)*FClamp(4*Dodge[B]+0.4*Lateral[B],0,1);
}

function TryBurst()
{
    local vector Front, Side, Axis, Perp, Speed, Travel;
    local float Carry, Scale;
    local int I, Mode;
    local string LabelText;
    if (Ace.Weapon == None || Ace.Weapon.IsA('Translocator') ||
        Ace.Region.Zone.ZoneGravity.Z > -800 || !Ace.bCanJump)
        return;
    Front = Normal(Flat(AimPoint-Ace.Location));
    if ((Normal(Flat(vector(Ace.Rotation))) dot Front)<0.70)
        return;
    Side = vect(0,0,1) cross Front;
    Scale = Ace.GroundSpeed;
    NextBurst = Level.TimeSeconds + 0.12;
    for (I=0; I<3; I++)
    {
        Mode = 0;
        if (I==0 && bWithdraw)
            Mode = -1;
        else if (I==0 && bPress)
            Mode = 1;
        if (Mode!=0)
        {
            Axis = Mode*Front;
            Perp = Side;
        }
        else
        {
            Axis = StrafeSign*Side;
            if (I==2)
                Axis *= -1;
            if (I==1 && !bWithdraw && !bPress)
                continue;
            Perp = Front;
        }
        Carry = FClamp(Ace.Velocity dot Perp,-Scale,Scale);
        Speed = 1.5*Scale*Axis + Carry*Perp;
        Travel = Speed*(320.0 / -Ace.Region.Zone.ZoneGravity.Z) + 35*Normal(Speed);
        if (!Lane(Travel,true) || (Ace.Weapon.bSplashDamage &&
            !Ace.FastTrace(AimPoint,Ace.Location+Travel)))
            continue;
        if (Mode>0)
            LabelText = "advance";
        else if (Mode<0)
            LabelText = "retreat";
        else if ((Axis dot Side)<0)
            LabelText = "left";
        else
            LabelText = "right";
        Ace.SetFall();
        if (Mode>0 && Ace.HasAnim('DodgeF'))
            Ace.TweenAnim('DodgeF',0.20);
        else if (Mode<0 && Ace.HasAnim('DodgeB'))
            Ace.TweenAnim('DodgeB',0.20);
        else
            Ace.PlayDodge((Axis dot Side)<0);
        LastLaunch = VSize(Speed);
        PeakLaunch = FMax(LastLaunch,PeakLaunch);
        Speed.Z = 160;
        Ace.Velocity = Speed;
        Ace.PlaySound(Ace.JumpSound,SLOT_Talk,1.0,true,800,1.0);
        Ace.SetPhysics(PHYS_Falling);
        Ace.GotoState('FallingState','Ducking');
        bInBurst = true;
        RoundBursts++;
        CareerBursts++;
        if (Mode>0)
            PursuitBursts++;
        if (Mode<0)
            RetreatBursts++;
        TouchMemory();
        RecordEvent("Dodge " $ LabelText @ int(LastLaunch) @ "UU/s");
        return;
    }
}

// Input-equivalent launch on a grounded frame. Never chain in midair.
function Tick(float DT)
{
    local vector V, Change;
    local float Step;
    local bool Fighting;
    if (bInactive || Ace == None || Ace.bDeleteMe || Match.bGameEnded ||
        Ace.Health<=0 || Ace.IsInState('Dying') || Ace.IsInState('GameEnded'))
    {
        bInBurst = false;
        SeenTarget = None;
        WalkUntil = 0;
        return;
    }
    Fighting = SeenTarget != None && SeenTarget == Ace.Enemy &&
        Level.TimeSeconds < AimUntil && IsHumanEnemy(SeenTarget) && SeenTarget.Health>0;
    if (Fighting)
    {
        Ace.Focus = AimPoint;
        Ace.DesiredRotation = rotator(AimPoint-Ace.Location);
    }
    if (Ace.Physics != PHYS_Walking || Ace.Region.Zone.bWaterZone ||
        Ace.FootRegion.Zone.bPainZone || Mover(Ace.Base) != None)
        return;
    if (bInBurst)
    {
        bInBurst = false;
        NextBurst = Level.TimeSeconds + 0.35 + (1-Tempo)*0.14*FRand();
        Ace.Velocity *= 0.1;
    }
    if (BeltGoal == None && !Fighting && (!bFreeMap || !Ace.IsInState('Roaming')))
        return;
    if (Level.TimeSeconds >= WalkUntil)
        return;
    if (VSize(TravelDir)>0.5)
    {
        if (!Fighting)
            Ace.DesiredRotation = rotator(TravelDir);
        V = Flat(Ace.Velocity);
        Step = Ace.AccelRate * FMin(DT,0.06);
        Change = TravelDir*Ace.GroundSpeed - V;
        Ace.Acceleration = TravelDir*Ace.AccelRate;
        if (VSize(V) <= Ace.GroundSpeed+1)
            Ace.Velocity += Normal(Change)*FMin(Step,VSize(Change));
    }
    if (BeltGoal == None && Fighting && Level.TimeSeconds>=NextBurst && Ace.LineOfSightTo(SeenTarget))
        TryBurst();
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
    {
        SeenTarget = None;
        if (PursueBelt())
            return;
        if (Ace.Health > 0 && Ace.Physics == PHYS_Walking && Match.NumPlayers>0)
            Explore();
        return;
    }
    B = RangeBand(Ace.Enemy);
    ObserveHuman(PlayerPawn(Ace.Enemy), B);
    if (Level.TimeSeconds >= NextDecision)
    {
        ApplyHabits(B);
        NextDecision = Level.TimeSeconds + 1;
    }
    if (PursueBelt())
    {
        SeenTarget = PlayerPawn(Ace.Enemy);
        AimPoint = Ace.Enemy.Location;
        AimUntil = Level.TimeSeconds+0.26;
        return;
    }
    PlanFight(PlayerPawn(Ace.Enemy), B);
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
            Sender.ClientMessage("Shield Belt: " $ BeltState @ "secured on spawn runs this match:" @ BeltWins);
            Sender.ClientMessage("Launch last/peak " $ int(LastLaunch) $ "/" $ int(PeakLaunch) @ "UU/s, career retreats " $ RetreatBursts);
            Sender.ClientMessage("Local exploration=" $ bFreeMap);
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

