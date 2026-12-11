IF DB_ID(N'SteamDB') IS NULL
    CREATE DATABASE SteamDB;
GO
USE SteamDB;
GO


DROP TABLE IF EXISTS dbo.GameSessions;
DROP TABLE IF EXISTS dbo.Reviews;
DROP TABLE IF EXISTS dbo.PurchaseItems;
DROP TABLE IF EXISTS dbo.Purchases;
DROP TABLE IF EXISTS dbo.GameCategories;
DROP TABLE IF EXISTS dbo.Games;
DROP TABLE IF EXISTS dbo.Platforms;
DROP TABLE IF EXISTS dbo.Categories;
DROP TABLE IF EXISTS dbo.Developers;
DROP TABLE IF EXISTS dbo.Users;
GO

/* таблиците */
CREATE TABLE dbo.Users (
    UserID           INT IDENTITY(1,1) CONSTRAINT PK_Users PRIMARY KEY,
    Username         NVARCHAR(50)  NOT NULL CONSTRAINT UQ_Users_Username UNIQUE,
    Email            NVARCHAR(100) NOT NULL CONSTRAINT UQ_Users_Email UNIQUE,
    PasswordHash     NVARCHAR(255) NOT NULL,
    RegistrationDate DATETIME      NOT NULL CONSTRAINT DF_Users_RegDate DEFAULT GETDATE(),
    Status           NVARCHAR(20)  NOT NULL CONSTRAINT DF_Users_Status DEFAULT N'Active',
    CONSTRAINT CK_Users_Status CHECK (Status IN (N'Active', N'Inactive', N'Banned'))
);

CREATE TABLE dbo.Developers (
    DeveloperID INT IDENTITY(1,1) CONSTRAINT PK_Developers PRIMARY KEY,
    Name        NVARCHAR(100) NOT NULL,
    Country     NVARCHAR(50)  NULL,
    Website     NVARCHAR(200) NULL,
    CONSTRAINT CK_Developers_Name CHECK (LEN(LTRIM(RTRIM(Name))) > 0)
);

CREATE TABLE dbo.Categories (
    CategoryID   INT IDENTITY(1,1) CONSTRAINT PK_Categories PRIMARY KEY,
    CategoryName NVARCHAR(50)  NOT NULL CONSTRAINT UQ_Categories_Name UNIQUE,
    Description  NVARCHAR(255) NULL
);

CREATE TABLE dbo.Platforms (
    PlatformID   INT IDENTITY(1,1) CONSTRAINT PK_Platforms PRIMARY KEY,
    PlatformName NVARCHAR(20) NOT NULL CONSTRAINT UQ_Platforms_Name UNIQUE
);

CREATE TABLE dbo.Games (
    GameID       INT IDENTITY(1,1) CONSTRAINT PK_Games PRIMARY KEY,
    DeveloperID  INT            NOT NULL
                 CONSTRAINT FK_Games_Developers REFERENCES dbo.Developers(DeveloperID),
    Title        NVARCHAR(150)  NOT NULL,
    Description  NVARCHAR(MAX)  NULL,
    ReleaseDate  DATE           NOT NULL,
    Price        DECIMAL(10,2)  NOT NULL,
    CONSTRAINT CK_Games_Price CHECK (Price >= 0)
);

CREATE TABLE dbo.GameCategories (
    GameID     INT NOT NULL CONSTRAINT FK_GameCategories_Games REFERENCES dbo.Games(GameID),
    CategoryID INT NOT NULL CONSTRAINT FK_GameCategories_Categories REFERENCES dbo.Categories(CategoryID),
    CONSTRAINT PK_GameCategories PRIMARY KEY (GameID, CategoryID)
);

CREATE TABLE dbo.Purchases (
    PurchaseID     INT IDENTITY(1,1) CONSTRAINT PK_Purchases PRIMARY KEY,
    UserID         INT           NOT NULL CONSTRAINT FK_Purchases_Users REFERENCES dbo.Users(UserID),
    PurchaseDate   DATETIME      NOT NULL CONSTRAINT DF_Purchases_Date DEFAULT GETDATE(),
    TotalPrice     DECIMAL(10,2) NOT NULL,
    PurchaseStatus NVARCHAR(20)  NOT NULL CONSTRAINT DF_Purchases_Status DEFAULT N'Pending',
    CONSTRAINT CK_Purchases_Total  CHECK (TotalPrice >= 0),
    CONSTRAINT CK_Purchases_Status CHECK (PurchaseStatus IN (N'Pending', N'Completed', N'Cancelled', N'Refunded'))
);

CREATE TABLE dbo.PurchaseItems (
    PurchaseID      INT NOT NULL CONSTRAINT FK_PurchaseItems_Purchases REFERENCES dbo.Purchases(PurchaseID),
    GameID          INT NOT NULL CONSTRAINT FK_PurchaseItems_Games REFERENCES dbo.Games(GameID),
    PriceAtPurchase DECIMAL(10,2) NOT NULL,
    CONSTRAINT PK_PurchaseItems PRIMARY KEY (PurchaseID, GameID),
    CONSTRAINT CK_PurchaseItems_Price CHECK (PriceAtPurchase >= 0)
);

CREATE TABLE dbo.Reviews (
    ReviewID   INT IDENTITY(1,1) CONSTRAINT PK_Reviews PRIMARY KEY,
    UserID     INT NOT NULL CONSTRAINT FK_Reviews_Users REFERENCES dbo.Users(UserID),
    GameID     INT NOT NULL CONSTRAINT FK_Reviews_Games REFERENCES dbo.Games(GameID),
    Rating     INT NOT NULL,
    Comment    NVARCHAR(1000) NULL,
    ReviewDate DATETIME NOT NULL CONSTRAINT DF_Reviews_Date DEFAULT GETDATE(),
    IsActive   BIT NOT NULL CONSTRAINT DF_Reviews_Active DEFAULT 1,
    CONSTRAINT CK_Reviews_Rating CHECK (Rating BETWEEN 1 AND 10)
);

-- Потребителят може да има само едно активно ревю за дадена игра
CREATE UNIQUE INDEX UX_Reviews_ActiveUserGame
    ON dbo.Reviews (UserID, GameID) WHERE IsActive = 1;

CREATE TABLE dbo.GameSessions (
    SessionID       INT IDENTITY(1,1) CONSTRAINT PK_GameSessions PRIMARY KEY,
    UserID          INT NOT NULL CONSTRAINT FK_GameSessions_Users REFERENCES dbo.Users(UserID),
    GameID          INT NOT NULL CONSTRAINT FK_GameSessions_Games REFERENCES dbo.Games(GameID),
    PlatformID      INT NOT NULL CONSTRAINT FK_GameSessions_Platforms REFERENCES dbo.Platforms(PlatformID),
    StartTime       DATETIME NOT NULL,
    DurationMinutes INT NOT NULL,
    CONSTRAINT CK_GameSessions_Duration CHECK (DurationMinutes > 0)
);


CREATE INDEX IX_Games_DeveloperID      ON dbo.Games (DeveloperID);
CREATE INDEX IX_Purchases_UserID       ON dbo.Purchases (UserID);
CREATE INDEX IX_PurchaseItems_GameID   ON dbo.PurchaseItems (GameID);
CREATE INDEX IX_Reviews_GameID         ON dbo.Reviews (GameID);
CREATE INDEX IX_GameSessions_UserGame  ON dbo.GameSessions (UserID, GameID);
GO

/* Функции  */

-- Средна оценка на играта
CREATE OR ALTER FUNCTION dbo.fn_GetAverageRating (@GameID INT)
RETURNS DECIMAL(4,2)
AS
BEGIN
    DECLARE @Avg DECIMAL(4,2);

    SELECT @Avg = AVG(CAST(Rating AS DECIMAL(5,2)))
    FROM dbo.Reviews
    WHERE GameID = @GameID AND IsActive = 1;

    RETURN ISNULL(@Avg, 0);
END;
GO

-- ако потребителят притежава играта
CREATE OR ALTER FUNCTION dbo.fn_UserOwnsGame (@UserID INT, @GameID INT)
RETURNS BIT
AS
BEGIN
    DECLARE @Owns BIT = 0;

    IF EXISTS (
        SELECT 1
        FROM dbo.Purchases p
        JOIN dbo.PurchaseItems pi ON pi.PurchaseID = p.PurchaseID
        WHERE p.UserID = @UserID
          AND pi.GameID = @GameID
          AND p.PurchaseStatus = N'Completed'
    )
        SET @Owns = 1;

    RETURN @Owns;
END;
GO


/* процедурa */

CREATE OR ALTER PROCEDURE dbo.sp_PurchaseGame
    @UserID     INT,
    @GameID     INT,
    @PurchaseID INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @Price DECIMAL(10,2);

    IF NOT EXISTS (SELECT 1 FROM dbo.Users WHERE UserID = @UserID AND Status = N'Active')
    BEGIN
        THROW 50001, 'User does not exist or is not active.', 1;
    END;

    SELECT @Price = Price FROM dbo.Games WHERE GameID = @GameID;

    IF @Price IS NULL
    BEGIN
        THROW 50002, 'Game does not exist.', 1;
    END;

    IF dbo.fn_UserOwnsGame(@UserID, @GameID) = 1
    BEGIN
        THROW 50003, 'The user already owns this game.', 1;
    END;

    BEGIN TRY
        BEGIN TRANSACTION;

        INSERT INTO dbo.Purchases (UserID, PurchaseDate, TotalPrice, PurchaseStatus)
        VALUES (@UserID, GETDATE(), @Price, N'Completed');

        SET @PurchaseID = SCOPE_IDENTITY();

        INSERT INTO dbo.PurchaseItems (PurchaseID, GameID, PriceAtPurchase)
        VALUES (@PurchaseID, @GameID, @Price);

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO

/* Тригери  */

-- Само собствениците на дадена игра могат да я оценяват
CREATE OR ALTER TRIGGER dbo.trg_Reviews_CheckOwnership
ON dbo.Reviews
AFTER INSERT
AS
BEGIN
    SET NOCOUNT ON;

    IF EXISTS (SELECT 1 FROM inserted i WHERE dbo.fn_UserOwnsGame(i.UserID, i.GameID) = 0)
    BEGIN
        ROLLBACK TRANSACTION;
        THROW 50010, 'Only users who own the game can publish a review.', 1;
    END;
END;
GO

-- Само собственици на играта могат да я стартират
CREATE OR ALTER TRIGGER dbo.trg_GameSessions_CheckOwnership
ON dbo.GameSessions
AFTER INSERT
AS
BEGIN
    SET NOCOUNT ON;

    IF EXISTS (SELECT 1 FROM inserted i WHERE dbo.fn_UserOwnsGame(i.UserID, i.GameID) = 0)
    BEGIN
        ROLLBACK TRANSACTION;
        THROW 50011, 'Only users who own the game can start a game session.', 1;
    END;
END;
GO



INSERT INTO dbo.Developers (Name, Country, Website) VALUES
(N'Valve',              N'USA',    N'https://www.valvesoftware.com'),
(N'CD Projekt Red',     N'Poland', N'https://www.cdprojektred.com'),
(N'Rockstar Games',     N'USA',    N'https://www.rockstargames.com'),
(N'FromSoftware',       N'Japan',  N'https://www.fromsoftware.jp'),
(N'Ubisoft',            N'France', N'https://www.ubisoft.com'),
(N'Mojang Studios',     N'Sweden', N'https://www.minecraft.net');

INSERT INTO dbo.Categories (CategoryName, Description) VALUES
(N'Action',     N'Fast-paced games focused on reflexes and combat'),
(N'RPG',        N'Role-playing games with character progression'),
(N'Strategy',   N'Games focused on planning and tactics'),
(N'Shooter',    N'First-person and third-person shooters'),
(N'Adventure',  N'Story-driven exploration games'),
(N'Sandbox',    N'Open-ended creative games'),
(N'Open World', N'Large worlds with free exploration');

INSERT INTO dbo.Platforms (PlatformName) VALUES (N'Windows'), (N'Linux'), (N'macOS');

INSERT INTO dbo.Users (Username, Email, PasswordHash, RegistrationDate, Status) VALUES
(N'ivan_petrov',        N'ivan.petrov@mail.bg',        CONVERT(NVARCHAR(255), HASHBYTES('SHA2_256', N'ivan123'), 2),    '2025-01-15', N'Active'),
(N'maria_georgieva',    N'maria.georgieva@mail.bg',    CONVERT(NVARCHAR(255), HASHBYTES('SHA2_256', N'maria123'), 2),   '2025-02-03', N'Active'),
(N'georgi_dimitrov',    N'georgi.dimitrov@mail.bg',    CONVERT(NVARCHAR(255), HASHBYTES('SHA2_256', N'georgi123'), 2),  '2025-03-20', N'Active'),
(N'elena_ivanova',      N'elena.ivanova@mail.bg',      CONVERT(NVARCHAR(255), HASHBYTES('SHA2_256', N'elena123'), 2),   '2025-05-11', N'Active'),
(N'petar_stoyanov',     N'petar.stoyanov@mail.bg',     CONVERT(NVARCHAR(255), HASHBYTES('SHA2_256', N'petar123'), 2),   '2025-06-30', N'Active'),
(N'nikolay_kolev',      N'nikolay.kolev@mail.bg',      CONVERT(NVARCHAR(255), HASHBYTES('SHA2_256', N'nikolay123'), 2), '2025-08-09', N'Active'),
(N'desislava_angelova', N'desislava.angelova@mail.bg', CONVERT(NVARCHAR(255), HASHBYTES('SHA2_256', N'desi123'), 2),    '2025-09-17', N'Active'),
(N'stefan_todorov',     N'stefan.todorov@mail.bg',     CONVERT(NVARCHAR(255), HASHBYTES('SHA2_256', N'stefan123'), 2),  '2025-11-02', N'Inactive');

INSERT INTO dbo.Games (DeveloperID, Title, Description, ReleaseDate, Price) VALUES
(1, N'Half-Life 2',               N'Legendary first-person shooter with physics-based gameplay.', '2004-11-16',  9.99),
(1, N'Portal 2',                  N'Puzzle-platformer built around the portal gun.',              '2011-04-19',  9.99),
(1, N'Counter-Strike 2',          N'Competitive team-based tactical shooter.',                    '2023-09-27',  0.00),
(2, N'The Witcher 3: Wild Hunt',  N'Story-rich fantasy RPG in an open world.',                    '2015-05-19', 39.99),
(2, N'Cyberpunk 2077',            N'Open-world action RPG set in Night City.',                    '2020-12-10', 59.99),
(3, N'Red Dead Redemption 2',     N'Western open-world adventure.',                               '2019-12-05', 59.99),
(3, N'Grand Theft Auto V',        N'Open-world action game with a large online mode.',            '2015-04-14', 29.99),
(4, N'Elden Ring',                N'Challenging open-world action RPG.',                          '2022-02-25', 59.99),
(5, N'Assassin''s Creed Valhalla',N'Viking-era action RPG.',                                      '2020-11-10', 49.99),
(6, N'Minecraft',                 N'Sandbox game about building and survival.',                   '2011-11-18', 26.95);

INSERT INTO dbo.GameCategories (GameID, CategoryID) VALUES
(1,1),(1,4),
(2,5),(2,1),
(3,4),(3,1),
(4,2),(4,5),(4,7),
(5,2),(5,1),(5,7),
(6,1),(6,5),(6,7),
(7,1),(7,7),
(8,1),(8,2),(8,7),
(9,1),(9,2),(9,7),
(10,6),(10,5);

INSERT INTO dbo.Purchases (UserID, PurchaseDate, TotalPrice, PurchaseStatus) VALUES
(1, '2025-02-10', 39.99,  N'Completed'),  
(1, '2025-04-05', 19.98,  N'Completed'),  
(2, '2025-03-12', 59.99,  N'Completed'),  
(2, '2025-07-21', 59.99,  N'Completed'),  
(3, '2025-04-18', 56.94,  N'Completed'),  
(3, '2025-09-02', 59.99,  N'Refunded'),   
(4, '2025-06-25', 59.99,  N'Completed'),  
(5, '2025-08-14', 109.98, N'Completed'),  
(5, '2025-10-01', 59.99,  N'Cancelled'),  
(6, '2025-10-20', 26.95,  N'Completed'),  
(7, '2025-11-15', 99.98,  N'Completed'),  
(7, '2026-01-08', 49.99,  N'Pending'),    
(4, '2026-02-14', 49.98,  N'Completed'),  
(6, '2026-03-03', 9.99,   N'Completed'),  
(8, '2026-03-20', 0.00,   N'Completed');  

INSERT INTO dbo.PurchaseItems (PurchaseID, GameID, PriceAtPurchase) VALUES
(1, 4, 39.99),
(2, 1, 9.99),  (2, 2, 9.99),
(3, 5, 59.99),
(4, 8, 59.99),
(5, 7, 29.99), (5, 10, 26.95),
(6, 6, 59.99),
(7, 6, 59.99),
(8, 8, 59.99), (8, 9, 49.99),
(9, 5, 59.99),
(10, 10, 26.95), (10, 3, 0.00),
(11, 4, 39.99), (11, 5, 59.99),
(12, 9, 49.99),
(13, 2, 9.99), (13, 4, 39.99),
(14, 1, 9.99),
(15, 3, 0.00);

-- Отзиви (тригерът проверява дали притежават играта)
INSERT INTO dbo.Reviews (UserID, GameID, Rating, Comment, ReviewDate, IsActive) VALUES
(1, 4,  10, N'Great story and a huge world.',        '2025-03-01', 1),
(1, 1,   9, N'A classic shooter.',                   '2025-04-20', 1),
(2, 5,   8, N'Good after the patches.',              '2025-04-10', 1),
(2, 8,  10, N'Challenging and beautiful.',           '2025-08-30', 1),
(3, 7,   8, N'Fun both online and offline.',         '2025-05-05', 1),
(3, 10,  9, N'Endless creativity.',                  '2025-05-20', 1),
(4, 6,  10, N'A masterpiece of storytelling.',       '2025-08-01', 1),
(5, 8,   9, N'Hard but rewarding.',                  '2025-09-10', 1),
(6, 10,  7, N'Fun, but gets repetitive.',            '2025-11-05', 1),
(6, 3,   6, N'Good gameplay, tough community.',      '2025-11-10', 1),
(7, 4,   9, N'One of the best RPGs ever made.',      '2025-12-01', 1),
(7, 5,   5, N'First impression: too many bugs.',     '2025-11-20', 0),  -- старо, неактивно ревю
(7, 5,   8, N'Much better after the updates.',       '2026-01-20', 1),
(4, 2,   9, N'Clever puzzles and great humor.',      '2026-03-01', 1),
(8, 3,   5, N'Not for me.',                          '2026-04-01', 1);

-- Игрални сесии (тригерът проверява дали притежат играта). PlatformID: 1=Windows, 2=Linux, 3=macOS
INSERT INTO dbo.GameSessions (UserID, GameID, PlatformID, StartTime, DurationMinutes) VALUES
(1, 4, 1, '2025-02-12 20:00', 180),
(1, 4, 1, '2025-02-20 21:30', 120),
(1, 1, 1, '2025-04-08 19:00',  90),
(1, 2, 1, '2025-04-10 18:30', 150),
(1, 4, 1, '2025-05-01 20:00', 200),
(2, 5, 1, '2025-03-15 22:00', 240),
(2, 5, 1, '2025-03-22 21:00', 180),
(2, 8, 2, '2025-07-25 20:00', 300),
(2, 8, 1, '2025-08-02 19:30', 210),
(3, 7, 1, '2025-04-20 17:00', 120),
(3, 10, 3, '2025-04-25 16:00',  90),
(3, 10, 3, '2025-06-14 15:00', 160),
(4, 6, 1, '2025-06-28 20:00', 270),
(4, 6, 1, '2025-07-05 20:30', 190),
(4, 2, 1, '2026-02-16 19:00', 130),
(5, 8, 1, '2025-08-16 21:00', 260),
(5, 9, 2, '2025-08-20 20:00', 150),
(5, 9, 2, '2025-09-03 21:00', 180),
(6, 10, 2, '2025-10-22 18:00', 100),
(6, 3, 2, '2025-10-25 22:00',  75),
(6, 1, 2, '2026-03-05 20:00',  60),
(7, 4, 1, '2025-11-17 21:00', 220),
(7, 5, 1, '2025-11-18 22:00', 140),
(7, 5, 1, '2026-01-10 21:00', 195),
(8, 3, 1, '2026-03-21 23:00',  45);
GO




DECLARE @NewPurchase INT;
EXEC dbo.sp_PurchaseGame @UserID = 6, @GameID = 5, @PurchaseID = @NewPurchase OUTPUT;
SELECT @NewPurchase AS NewPurchaseID;

--   ---     средна оценка на мач
SELECT g.GameID, g.Title, dbo.fn_GetAverageRating(g.GameID) AS AvgRating
FROM dbo.Games g
ORDER BY AvgRating DESC;



-- Най-продавани игри (само завършени покупки)
SELECT g.Title, COUNT(*) AS CopiesSold, SUM(pi.PriceAtPurchase) AS Revenue
FROM dbo.PurchaseItems pi
JOIN dbo.Purchases p ON p.PurchaseID = pi.PurchaseID
JOIN dbo.Games g     ON g.GameID = pi.GameID
WHERE p.PurchaseStatus = N'Completed'
GROUP BY g.Title
ORDER BY CopiesSold DESC, Revenue DESC;

-- Приходи по месеци
SELECT YEAR(p.PurchaseDate) AS [Year], MONTH(p.PurchaseDate) AS [Month], SUM(p.TotalPrice) AS Revenue
FROM dbo.Purchases p
WHERE p.PurchaseStatus = N'Completed'
GROUP BY YEAR(p.PurchaseDate), MONTH(p.PurchaseDate)
ORDER BY [Year], [Month];

-- Общо игрово време на игра (час)
SELECT g.Title, SUM(s.DurationMinutes) / 60.0 AS TotalHours, COUNT(*) AS Sessions
FROM dbo.GameSessions s
JOIN dbo.Games g ON g.GameID = s.GameID
GROUP BY g.Title
ORDER BY TotalHours DESC;
