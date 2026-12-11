IF DB_ID(N'SteamDB') IS NULL
    THROW 50100, 'Database SteamDB not found. Run steam_database.sql first.', 1;
GO

IF DB_ID(N'SteamDW') IS NULL
    CREATE DATABASE SteamDW;
GO
USE SteamDW;
GO


DROP TABLE IF EXISTS dbo.FactReviews;
DROP TABLE IF EXISTS dbo.FactGameSessions;
DROP TABLE IF EXISTS dbo.FactPurchases;
DROP TABLE IF EXISTS dbo.DimPlatform;
DROP TABLE IF EXISTS dbo.DimCategory;
DROP TABLE IF EXISTS dbo.DimDeveloper;
DROP TABLE IF EXISTS dbo.DimGame;
DROP TABLE IF EXISTS dbo.DimUser;
DROP TABLE IF EXISTS dbo.DimDate;
GO


CREATE TABLE dbo.DimDate (
    DateKey    INT          NOT NULL CONSTRAINT PK_DimDate PRIMARY KEY,   
    FullDate   DATE         NOT NULL CONSTRAINT UQ_DimDate_FullDate UNIQUE,
    [Day]      TINYINT      NOT NULL,
    [Month]    TINYINT      NOT NULL,
    MonthName  NVARCHAR(20) NOT NULL,
    [Quarter]  TINYINT      NOT NULL,
    [Year]     SMALLINT     NOT NULL
);

CREATE TABLE dbo.DimUser (
    UserKey          INT IDENTITY(1,1) CONSTRAINT PK_DimUser PRIMARY KEY,
    UserID           INT           NOT NULL CONSTRAINT UQ_DimUser_UserID UNIQUE,   
    Username         NVARCHAR(50)  NOT NULL,
    RegistrationDate DATE          NOT NULL,
    Status           NVARCHAR(20)  NOT NULL
);

CREATE TABLE dbo.DimGame (
    GameKey     INT IDENTITY(1,1) CONSTRAINT PK_DimGame PRIMARY KEY,
    GameID      INT            NOT NULL CONSTRAINT UQ_DimGame_GameID UNIQUE,       
    Title       NVARCHAR(150)  NOT NULL,
    Price       DECIMAL(10,2)  NOT NULL,
    ReleaseDate DATE           NOT NULL
);

CREATE TABLE dbo.DimDeveloper (
    DeveloperKey INT IDENTITY(1,1) CONSTRAINT PK_DimDeveloper PRIMARY KEY,
    DeveloperID  INT           NOT NULL CONSTRAINT UQ_DimDeveloper_ID UNIQUE,      
    Name         NVARCHAR(100) NOT NULL,
    Country      NVARCHAR(50)  NOT NULL
);

CREATE TABLE dbo.DimCategory (
    CategoryKey  INT IDENTITY(1,1) CONSTRAINT PK_DimCategory PRIMARY KEY,
    CategoryID   INT           NOT NULL CONSTRAINT UQ_DimCategory_ID UNIQUE,       
    CategoryName NVARCHAR(50)  NOT NULL
);

CREATE TABLE dbo.DimPlatform (
    PlatformKey  INT IDENTITY(1,1) CONSTRAINT PK_DimPlatform PRIMARY KEY,
    PlatformID   INT          NOT NULL CONSTRAINT UQ_DimPlatform_ID UNIQUE,        
    PlatformName NVARCHAR(20) NOT NULL
);

/* факти */

CREATE TABLE dbo.FactPurchases (
    PurchaseID   INT NOT NULL,                       
    DateKey      INT NOT NULL CONSTRAINT FK_FactPurchases_Date      REFERENCES dbo.DimDate(DateKey),
    UserKey      INT NOT NULL CONSTRAINT FK_FactPurchases_User      REFERENCES dbo.DimUser(UserKey),
    GameKey      INT NOT NULL CONSTRAINT FK_FactPurchases_Game      REFERENCES dbo.DimGame(GameKey),
    DeveloperKey INT NOT NULL CONSTRAINT FK_FactPurchases_Developer REFERENCES dbo.DimDeveloper(DeveloperKey),
    CategoryKey  INT NOT NULL CONSTRAINT FK_FactPurchases_Category  REFERENCES dbo.DimCategory(CategoryKey),
    Quantity     INT NOT NULL CONSTRAINT DF_FactPurchases_Qty DEFAULT 1,
    Revenue      DECIMAL(10,2) NOT NULL,
    CONSTRAINT PK_FactPurchases PRIMARY KEY (PurchaseID, GameKey),
    CONSTRAINT CK_FactPurchases_Revenue CHECK (Revenue >= 0)
);


CREATE TABLE dbo.FactGameSessions (
    SessionID       INT NOT NULL CONSTRAINT PK_FactGameSessions PRIMARY KEY,  
    DateKey         INT NOT NULL CONSTRAINT FK_FactSessions_Date      REFERENCES dbo.DimDate(DateKey),
    UserKey         INT NOT NULL CONSTRAINT FK_FactSessions_User      REFERENCES dbo.DimUser(UserKey),
    GameKey         INT NOT NULL CONSTRAINT FK_FactSessions_Game      REFERENCES dbo.DimGame(GameKey),
    DeveloperKey    INT NOT NULL CONSTRAINT FK_FactSessions_Developer REFERENCES dbo.DimDeveloper(DeveloperKey),
    CategoryKey     INT NOT NULL CONSTRAINT FK_FactSessions_Category  REFERENCES dbo.DimCategory(CategoryKey),
    PlatformKey     INT NOT NULL CONSTRAINT FK_FactSessions_Platform  REFERENCES dbo.DimPlatform(PlatformKey),
    DurationMinutes INT NOT NULL,
    SessionCount    INT NOT NULL CONSTRAINT DF_FactSessions_Count DEFAULT 1,
    CONSTRAINT CK_FactSessions_Duration CHECK (DurationMinutes > 0)
);


CREATE TABLE dbo.FactReviews (
    ReviewID     INT NOT NULL CONSTRAINT PK_FactReviews PRIMARY KEY,           
    DateKey      INT NOT NULL CONSTRAINT FK_FactReviews_Date      REFERENCES dbo.DimDate(DateKey),
    UserKey      INT NOT NULL CONSTRAINT FK_FactReviews_User      REFERENCES dbo.DimUser(UserKey),
    GameKey      INT NOT NULL CONSTRAINT FK_FactReviews_Game      REFERENCES dbo.DimGame(GameKey),
    DeveloperKey INT NOT NULL CONSTRAINT FK_FactReviews_Developer REFERENCES dbo.DimDeveloper(DeveloperKey),
    CategoryKey  INT NOT NULL CONSTRAINT FK_FactReviews_Category  REFERENCES dbo.DimCategory(CategoryKey),
    Rating       INT NOT NULL,
    ReviewCount  INT NOT NULL CONSTRAINT DF_FactReviews_Count DEFAULT 1,
    CONSTRAINT CK_FactReviews_Rating CHECK (Rating BETWEEN 1 AND 10)
);


CREATE INDEX IX_FactPurchases_Date  ON dbo.FactPurchases (DateKey);
CREATE INDEX IX_FactPurchases_Game  ON dbo.FactPurchases (GameKey);
CREATE INDEX IX_FactSessions_Date   ON dbo.FactGameSessions (DateKey);
CREATE INDEX IX_FactSessions_Game   ON dbo.FactGameSessions (GameKey);
CREATE INDEX IX_FactReviews_Game    ON dbo.FactReviews (GameKey);
GO

/* */
CREATE OR ALTER PROCEDURE dbo.sp_LoadDW
AS
BEGIN
    SET NOCOUNT ON;

    BEGIN TRY
        BEGIN TRANSACTION;

        
        DELETE FROM dbo.FactReviews;
        DELETE FROM dbo.FactGameSessions;
        DELETE FROM dbo.FactPurchases;
        DELETE FROM dbo.DimPlatform;
        DELETE FROM dbo.DimCategory;
        DELETE FROM dbo.DimDeveloper;
        DELETE FROM dbo.DimGame;
        DELETE FROM dbo.DimUser;
        DELETE FROM dbo.DimDate;

        DBCC CHECKIDENT ('dbo.DimUser',      RESEED, 0) WITH NO_INFOMSGS;
        DBCC CHECKIDENT ('dbo.DimGame',      RESEED, 0) WITH NO_INFOMSGS;
        DBCC CHECKIDENT ('dbo.DimDeveloper', RESEED, 0) WITH NO_INFOMSGS;
        DBCC CHECKIDENT ('dbo.DimCategory',  RESEED, 0) WITH NO_INFOMSGS;
        DBCC CHECKIDENT ('dbo.DimPlatform',  RESEED, 0) WITH NO_INFOMSGS;

        
        ;WITH d AS (
            SELECT CAST('2024-01-01' AS DATE) AS dt
            UNION ALL
            SELECT DATEADD(DAY, 1, dt) FROM d WHERE dt < '2030-12-31'
        )
        INSERT INTO dbo.DimDate (DateKey, FullDate, [Day], [Month], MonthName, [Quarter], [Year])
        SELECT CONVERT(INT, CONVERT(CHAR(8), dt, 112)),
               dt,
               DAY(dt),
               MONTH(dt),
               DATENAME(MONTH, dt),
               DATEPART(QUARTER, dt),
               YEAR(dt)
        FROM d
        OPTION (MAXRECURSION 0);

        
        INSERT INTO dbo.DimUser (UserID, Username, RegistrationDate, Status)
        SELECT UserID, Username, CAST(RegistrationDate AS DATE), Status
        FROM SteamDB.dbo.Users;

        INSERT INTO dbo.DimGame (GameID, Title, Price, ReleaseDate)
        SELECT GameID, Title, Price, ReleaseDate
        FROM SteamDB.dbo.Games;

        INSERT INTO dbo.DimDeveloper (DeveloperID, Name, Country)
        SELECT DeveloperID, Name, ISNULL(Country, N'Unknown')
        FROM SteamDB.dbo.Developers;

        INSERT INTO dbo.DimCategory (CategoryID, CategoryName)
        SELECT CategoryID, CategoryName
        FROM SteamDB.dbo.Categories;

        INSERT INTO dbo.DimPlatform (PlatformID, PlatformName)
        SELECT PlatformID, PlatformName
        FROM SteamDB.dbo.Platforms;

        
        SELECT GameID, MIN(CategoryID) AS CategoryID
        INTO #MainCategory
        FROM SteamDB.dbo.GameCategories
        GROUP BY GameID;

        
        INSERT INTO dbo.FactPurchases (PurchaseID, DateKey, UserKey, GameKey, DeveloperKey, CategoryKey, Quantity, Revenue)
        SELECT p.PurchaseID,
               CONVERT(INT, CONVERT(CHAR(8), p.PurchaseDate, 112)),
               du.UserKey, dg.GameKey, dd.DeveloperKey, dc.CategoryKey,
               1,
               pi.PriceAtPurchase
        FROM SteamDB.dbo.Purchases p
        JOIN SteamDB.dbo.PurchaseItems pi ON pi.PurchaseID = p.PurchaseID
        JOIN SteamDB.dbo.Games g          ON g.GameID = pi.GameID
        JOIN #MainCategory mc             ON mc.GameID = g.GameID
        JOIN dbo.DimUser du               ON du.UserID = p.UserID
        JOIN dbo.DimGame dg               ON dg.GameID = g.GameID
        JOIN dbo.DimDeveloper dd          ON dd.DeveloperID = g.DeveloperID
        JOIN dbo.DimCategory dc           ON dc.CategoryID = mc.CategoryID
        WHERE p.PurchaseStatus = N'Completed';

        
        INSERT INTO dbo.FactGameSessions (SessionID, DateKey, UserKey, GameKey, DeveloperKey, CategoryKey, PlatformKey, DurationMinutes, SessionCount)
        SELECT s.SessionID,
               CONVERT(INT, CONVERT(CHAR(8), s.StartTime, 112)),
               du.UserKey, dg.GameKey, dd.DeveloperKey, dc.CategoryKey, dp.PlatformKey,
               s.DurationMinutes,
               1
        FROM SteamDB.dbo.GameSessions s
        JOIN SteamDB.dbo.Games g ON g.GameID = s.GameID
        JOIN #MainCategory mc    ON mc.GameID = g.GameID
        JOIN dbo.DimUser du      ON du.UserID = s.UserID
        JOIN dbo.DimGame dg      ON dg.GameID = g.GameID
        JOIN dbo.DimDeveloper dd ON dd.DeveloperID = g.DeveloperID
        JOIN dbo.DimCategory dc  ON dc.CategoryID = mc.CategoryID
        JOIN dbo.DimPlatform dp  ON dp.PlatformID = s.PlatformID;

        
        INSERT INTO dbo.FactReviews (ReviewID, DateKey, UserKey, GameKey, DeveloperKey, CategoryKey, Rating, ReviewCount)
        SELECT r.ReviewID,
               CONVERT(INT, CONVERT(CHAR(8), r.ReviewDate, 112)),
               du.UserKey, dg.GameKey, dd.DeveloperKey, dc.CategoryKey,
               r.Rating,
               1
        FROM SteamDB.dbo.Reviews r
        JOIN SteamDB.dbo.Games g ON g.GameID = r.GameID
        JOIN #MainCategory mc    ON mc.GameID = g.GameID
        JOIN dbo.DimUser du      ON du.UserID = r.UserID
        JOIN dbo.DimGame dg      ON dg.GameID = g.GameID
        JOIN dbo.DimDeveloper dd ON dd.DeveloperID = g.DeveloperID
        JOIN dbo.DimCategory dc  ON dc.CategoryID = mc.CategoryID
        WHERE r.IsActive = 1;

        DROP TABLE #MainCategory;

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO


EXEC dbo.sp_LoadDW;
GO


SELECT 'DimDate' AS TableName, COUNT(*) AS Rows FROM dbo.DimDate
UNION ALL SELECT 'DimUser',          COUNT(*) FROM dbo.DimUser
UNION ALL SELECT 'DimGame',          COUNT(*) FROM dbo.DimGame
UNION ALL SELECT 'DimDeveloper',     COUNT(*) FROM dbo.DimDeveloper
UNION ALL SELECT 'DimCategory',      COUNT(*) FROM dbo.DimCategory
UNION ALL SELECT 'DimPlatform',      COUNT(*) FROM dbo.DimPlatform
UNION ALL SELECT 'FactPurchases',    COUNT(*) FROM dbo.FactPurchases
UNION ALL SELECT 'FactGameSessions', COUNT(*) FROM dbo.FactGameSessions
UNION ALL SELECT 'FactReviews',      COUNT(*) FROM dbo.FactReviews;


SELECT g.Title, SUM(f.Quantity) AS CopiesSold, SUM(f.Revenue) AS Revenue
FROM dbo.FactPurchases f
JOIN dbo.DimGame g ON g.GameKey = f.GameKey
GROUP BY g.Title
ORDER BY CopiesSold DESC, Revenue DESC;


SELECT d.[Year], d.[Month], d.MonthName, SUM(f.Revenue) AS Revenue
FROM dbo.FactPurchases f
JOIN dbo.DimDate d ON d.DateKey = f.DateKey
GROUP BY d.[Year], d.[Month], d.MonthName
ORDER BY d.[Year], d.[Month];


SELECT c.CategoryName, SUM(f.Quantity) AS CopiesSold, SUM(f.Revenue) AS Revenue
FROM dbo.FactPurchases f
JOIN dbo.DimCategory c ON c.CategoryKey = f.CategoryKey
GROUP BY c.CategoryName
ORDER BY Revenue DESC;


SELECT dv.Name, dv.Country, SUM(f.Revenue) AS Revenue
FROM dbo.FactPurchases f
JOIN dbo.DimDeveloper dv ON dv.DeveloperKey = f.DeveloperKey
GROUP BY dv.Name, dv.Country
ORDER BY Revenue DESC;


SELECT d.[Year], d.[Month], g.Title, SUM(f.DurationMinutes) / 60.0 AS Hours
FROM dbo.FactGameSessions f
JOIN dbo.DimGame g ON g.GameKey = f.GameKey
JOIN dbo.DimDate d ON d.DateKey = f.DateKey
GROUP BY d.[Year], d.[Month], g.Title
ORDER BY d.[Year], d.[Month], Hours DESC;


SELECT p.PlatformName, SUM(f.DurationMinutes) AS TotalMinutes,
       AVG(CAST(f.DurationMinutes AS DECIMAL(10,2))) AS AvgSessionMinutes
FROM dbo.FactGameSessions f
JOIN dbo.DimPlatform p ON p.PlatformKey = f.PlatformKey
GROUP BY p.PlatformName
ORDER BY TotalMinutes DESC;


SELECT g.Title, AVG(CAST(f.Rating AS DECIMAL(5,2))) AS AvgRating, SUM(f.ReviewCount) AS Reviews
FROM dbo.FactReviews f
JOIN dbo.DimGame g ON g.GameKey = f.GameKey
GROUP BY g.Title
ORDER BY AvgRating DESC, Reviews DESC;


SELECT
    (SELECT COUNT(DISTINCT PurchaseID) FROM dbo.FactPurchases)                    AS SuccessfulPurchases,
    (SELECT SUM(Revenue) FROM dbo.FactPurchases)                                  AS TotalRevenue,
    (SELECT SUM(Revenue) / COUNT(DISTINCT PurchaseID) FROM dbo.FactPurchases)     AS AvgPurchaseValue,
    (SELECT COUNT(*) FROM dbo.DimUser)                                            AS RegisteredUsers,
    (SELECT SUM(DurationMinutes) / 60.0 FROM dbo.FactGameSessions)                AS TotalPlayHours,
    (SELECT AVG(CAST(DurationMinutes AS DECIMAL(10,2))) FROM dbo.FactGameSessions) AS AvgSessionMinutes;
