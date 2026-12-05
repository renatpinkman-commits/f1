--процедура 1 очки пилотов

DROP PROCEDURE if EXISTS Points_drivers;

DELIMITER //

CREATE PROCEDURE Points_drivers()
BEGIN
    DECLARE v_sum int DEFAULT 0;
    DECLARE v_avg DEcimal (10, 2) DEFAULT 0;
    DECLARE v_status varchar (50);
    
    SELECT sum(points), avg(points)
    INTO v_sum, v_avg
    From session_results;
    
    IF v_avg >= 10 THEN
        SET v_status = 'Высокий средний балл';
    ELSE
        SET v_status = 'Низкий средний балл';
    END IF;
 
    SELECT 
        v_sum AS sum_points, 
        v_avg AS avg_points, 
        v_status AS result_status;
END//

DELIMITER ;


--процедура 2 полученные штрафы пилотов
DROP PROCEDURE IF EXISTS warn;

DELIMITER //

CREATE PROCEDURE warn()
BEGIN
    SELECT driver_id, stage_name, violation_type, penalty_params
    FROM penalties
    JOIN stages ON stages.stage_id = penalties.stage_id;
END //

DELIMITER ;



-- Функция 1 количество позиций на подиуме (1-3 место) по условию
DELIMITER //

CREATE FUNCTION count_podium_positions(p_driver_id varchar(20))
RETURNS int
reads sql data
BEGIN
    DECLARE v_podium_count int default 0;

    select count(*) into v_podium_count
    from session_results
    where driver_id = p_driver_id
      and finish_position is not null
      and finish_position <= 3;

    return v_podium_count;
end //

delimiter ;

-- Проверка функции:
select driver_full_name, count_podium_positions(driver_id) as podium_finishes
from drivers;

-- функция 2 количество результатоввыше порога
DROP FUNCTION IF EXISTS count_results_above_points;

DELIMITER //

CREATE FUNCTION count_results_above_points(
    p_driver_id VARCHAR(20),
    p_min_points DECIMAL(4,1)
)
RETURNS INT
READS SQL DATA
BEGIN
    DECLARE v_cnt INT DEFAULT 0;

    SELECT COUNT(*) INTO v_cnt
    FROM session_results
    WHERE driver_id = p_driver_id
      AND points > p_min_points;

    RETURN v_cnt;
END //

DELIMITER ;

-- Проверка функции (сколько раз пилот набрал больше 10 очков):
SELECT 
    driver_full_name, 
    count_results_above_points(driver_id, 10.0) AS races_over_10_pts
FROM drivers;



--Триггер 1 замена отрицательных очков

CREATE TRIGGER trg_check_points_before_insert
BEFORE INSERT ON session_results
FOR EACH ROW
SET NEW.points = GREATEST(NEW.points, 0.0);

--Проверка первого триггера

DELETE FROM session_results 
WHERE driver_id = 'PILOT-016' AND stage_id = 'GP-2026-08';
 
INSERT INTO session_results VALUES ('PILOT-016', 'GP-2026-08', 2, 10, 'Finished', -5.0, '00:01:15.000');
 
SELECT * FROM session_results 
WHERE driver_id = 'PILOT-016' AND stage_id = 'GP-2026-08';

--Триггер 2 возведние в верхний регистре ФИО

CREATE TRIGGER trg_format_driver_name
BEFORE INSERT ON drivers
FOR EACH ROW
SET NEW.driver_full_name = UPPER(NEW.driver_full_name);
 

--Проверка второго триггера 

INSERT INTO drivers VALUES ('PILOT-№', 'ФИО', 4, 'TEAM-01');

SELECT * FROM drivers WHERE driver_id = 'PILOT-004';



-- Таблица-архив для резервного копирования пилотов
create table drivers_backup (
    driver_id varchar(20),
    driver_full_name varchar(100),
    driver_number int,
    team_id varchar(20),
    backup_date timestamp default current_timestamp
);

--процедура с курсором для беэкапа
DELIMITER //

CREATE PROCEDURE SIMPLE_BACKUP_CURSOR()
BEGIN
    DECLARE V_DONE INT DEFAULT 0;
    DECLARE V_ID VARCHAR(20);
    DECLARE V_NAME VARCHAR(100);
    DECLARE V_NUM INT;
    DECLARE V_TEAM VARCHAR(20);

    DECLARE CUR_BACKUP CURSOR FOR
        SELECT DRIVER_ID, DRIVER_FULL_NAME, DRIVER_NUMBER, TEAM_ID
        FROM DRIVERS;

    -- 1 ОБРАБОТЧИК КОНЦА ДАННЫХ
    DECLARE CONTINUE HANDLER FOR NOT FOUND SET V_DONE = 1;

    -- 2 ОТКРЫВАЕМ КУРСОР
    OPEN CUR_BACKUP;

    -- 3 ЦИКЛ СЧИТЫВАНИЯ И КОПИРОВАНИЯ
    BACKUP_LOOP: LOOP
        FETCH CUR_BACKUP INTO V_ID, V_NAME, V_NUM, V_TEAM;

        IF V_DONE = 1 THEN
            LEAVE BACKUP_LOOP;
        END IF;

        -- ВСТАВЛЯЕМ СТРОКУ В АРХИВ
        INSERT INTO drivers_backup (driver_id, driver_full_name, driver_number, team_id)
        VALUES (V_ID, V_NAME, V_NUM, V_TEAM);
    END LOOP;

    -- 4 ЗАКРЫВАЕМ КУРСОР
    CLOSE CUR_BACKUP;
END //

DELIMITER ;

-- ВЫЗОВ ПРОЦЕДУРЫ:
CALL SIMPLE_BACKUP_CURSOR();

-- ПРОВЕРКА РЕЗУЛЬТАТА:
SELECT * FROM drivers_backup;


--5.4
-- 1 создание таблицы и загрузка csv
CREATE TABLE IF NOT EXISTS F1_ANALYTICS_RAW (
RECORD_ID INT,
DRIVER_ID VARCHAR(20),
DRIVER_NAME VARCHAR(100),
TEAM_RAW VARCHAR(100),
STAGE_ID VARCHAR(30),
RACE_DATE_STR VARCHAR(30),
LAP_TIME_SEC DECIMAL(6,2),
POINTS_STR VARCHAR(20)
);

-- загрузка данных из csv в таблицу
LOAD DATA INFILE 'C:/Users/s317ws10/Desktop/f1_analitucs_data.csv'
INTO TABLE F1_ANALYTICS_RAW
FIELDS TERMINATED BY ','
ENCLOSED BY '"'
LINES TERMINATED BY '\n'
IGNORE 1 ROWS
(RECORD_ID, DRIVER_ID, DRIVER_NAME, TEAM_RAW, STAGE_ID, RACE_DATE_STR, LAP_TIME_SEC, @V_POINTS)
SET POINTS_STR = NULLIF(TRIM(REPLACE(@V_POINTS, '\r', '')), ''),
RACE_DATE_STR = NULLIF(TRIM(RACE_DATE_STR), '');

-- проверка
SELECT * FROM F1_ANALYTICS_RAW;


-- 2 поиск записей с пропусками через isnull()
SELECT RECORD_ID, DRIVER_NAME, STAGE_ID, RACE_DATE_STR, POINTS_STR,
ISNULL(RACE_DATE_STR) AS IS_DATE_NULL,
ISNULL(POINTS_STR) AS IS_POINTS_NULL
FROM F1_ANALYTICS_RAW
WHERE ISNULL(RACE_DATE_STR) OR ISNULL(POINTS_STR);

--замена пропусков на значения по умолчанию через coalesce()
SELECT RECORD_ID, DRIVER_NAME, STAGE_ID,
COALESCE(RACE_DATE_STR, '2026-03-22') AS CLEAN_DATE_STR,
COALESCE(POINTS_STR, '0.0') AS CLEAN_POINTS_STR
FROM F1_ANALYTICS_RAW
WHERE RECORD_ID IN (13, 17);


--3 поиск дубликатов по группе ключевых полей
SELECT DRIVER_ID, DRIVER_NAME, STAGE_ID, LAP_TIME_SEC, POINTS_STR,
COUNT(*) AS DUPLICATE_COUNT
FROM F1_ANALYTICS_RAW
GROUP BY DRIVER_ID, DRIVER_NAME, STAGE_ID, LAP_TIME_SEC, POINTS_STR
HAVING COUNT(*) > 1;

--просмотер дубликатов
SELECT RECORD_ID, DRIVER_ID, DRIVER_NAME, STAGE_ID, LAP_TIME_SEC, POINTS_STR
FROM F1_ANALYTICS_RAW
WHERE DRIVER_ID = 'PILOT-001'
AND STAGE_ID = 'GP-2026-02';


--4 унификация
UPDATE F1_ANALYTICS_RAW
SET TEAM_RAW = CASE
WHEN LOWER(TRIM(TEAM_RAW)) IN ('ferrari', 'scuderia ferrari') THEN 'Ferrari'
ELSE TRIM(TEAM_RAW)
END;

--проверка уникальных названий
SELECT DISTINCT TEAM_RAW AS CLEAN_TEAM_NAME
FROM F1_ANALYTICS_RAW;


--5 преобразование типов данных
SELECT RECORD_ID, DRIVER_NAME, STAGE_ID,
STR_TO_DATE(COALESCE(RACE_DATE_STR, '2026-03-22'), '%Y-%m-%d') AS RACE_DATE,
CONVERT(
REPLACE(COALESCE(POINTS_STR, '0.0'), ',', '.'),
DECIMAL(5,1)
) AS POINTS_NUM,
CONVERT(LAP_TIME_SEC, DECIMAL(6,2)) AS LAP_TIME_NUM
FROM F1_ANALYTICS_RAW;


--6 проверка данных на наличие выбросов поиск аномальных значений (время > 120 сек или очки > 25.0)
SELECT RECORD_ID, DRIVER_NAME, STAGE_ID, LAP_TIME_SEC,
CONVERT(REPLACE(COALESCE(POINTS_STR, '0.0'), ',', '.'), DECIMAL(5,1)) AS POINTS_NUM,
CASE
WHEN LAP_TIME_SEC > 120.00
OR CONVERT(REPLACE(COALESCE(POINTS_STR, '0.0'), ',', '.'), DECIMAL(5,1)) > 25.0
THEN 'ВЫБРОС'
ELSE 'НОРМА'
END AS DATA_STATUS
FROM F1_ANALYTICS_RAW;


--7 описательная статистика
SELECT
COUNT(*) AS TOTAL_ROWS,
ROUND(AVG(LAP_TIME_SEC), 2) AS MEAN_LAP_TIME,
ROUND(STDDEV_SAMP(LAP_TIME_SEC), 2) AS STDDEV_SAMPLE_LAP_TIME,
ROUND(STDDEV_POP(LAP_TIME_SEC), 2) AS STDDEV_POP_LAP_TIME,
MIN(LAP_TIME_SEC) AS MIN_LAP_TIME,
MAX(LAP_TIME_SEC) AS MAX_LAP_TIME,
ROUND(MAX(LAP_TIME_SEC) - MIN(LAP_TIME_SEC), 2) AS RANGE_LAP_TIME
FROM F1_ANALYTICS_RAW
WHERE LAP_TIME_SEC <= 120.00;

--мода
SELECT
LAP_TIME_SEC AS MODE_LAP_TIME,
COUNT(*) AS FREQUENCY
FROM F1_ANALYTICS_RAW
WHERE LAP_TIME_SEC <= 120.00
GROUP BY LAP_TIME_SEC
ORDER BY FREQUENCY DESC, LAP_TIME_SEC ASC
LIMIT 1;

--медиана и квантиль
WITH RANKED_LAPS AS (
SELECT
LAP_TIME_SEC,
PERCENT_RANK() OVER (ORDER BY LAP_TIME_SEC) AS PCT_RANK
FROM F1_ANALYTICS_RAW
WHERE LAP_TIME_SEC <= 120.00
)
SELECT
MIN(CASE WHEN PCT_RANK >= 0.25 THEN LAP_TIME_SEC END) AS Q1_25,
MIN(CASE WHEN PCT_RANK >= 0.50 THEN LAP_TIME_SEC END) AS MEDIAN_50,
MIN(CASE WHEN PCT_RANK >= 0.75 THEN LAP_TIME_SEC END) AS Q3_75,
ROUND(
MIN(CASE WHEN PCT_RANK >= 0.75 THEN LAP_TIME_SEC END) -
MIN(CASE WHEN PCT_RANK >= 0.25 THEN LAP_TIME_SEC END),
2
) AS IQR_INTERQUARTILE_RANGE
FROM RANKED_LAPS;


--8 ранжирование
SELECT DRIVER_ID, DRIVER_NAME, STAGE_ID, LAP_TIME_SEC,
DENSE_RANK() OVER (
PARTITION BY STAGE_ID
ORDER BY LAP_TIME_SEC ASC
) AS LAP_RANK_IN_STAGE
FROM F1_ANALYTICS_RAW
WHERE LAP_TIME_SEC <= 120.00;

--квартильные группы по всему списку 
SELECT DRIVER_ID, DRIVER_NAME, STAGE_ID, LAP_TIME_SEC, NTILE(4) OVER (
ORDER BY LAP_TIME_SEC ASC
) AS SPEED_QUARTILE_GROUP
FROM F1_ANALYTICS_RAW
WHERE LAP_TIME_SEC <= 120.00;


--9 смещение (lag), rows‑фреймы и скользящее среднее
SELECT
DRIVER_ID,
DRIVER_NAME,
STAGE_ID,
LAP_TIME_SEC,

LAG(LAP_TIME_SEC, 1) OVER (
PARTITION BY DRIVER_ID
ORDER BY STAGE_ID ASC
) AS PREV_STAGE_LAP_TIME,

ROUND(
LAP_TIME_SEC - LAG(LAP_TIME_SEC, 1) OVER (
PARTITION BY DRIVER_ID
ORDER BY STAGE_ID ASC
),
2
) AS LAP_TIME_DIFF,
    
ROUND(
AVG(LAP_TIME_SEC) OVER (
PARTITION BY DRIVER_ID
ORDER BY STAGE_ID ASC
ROWS BETWEEN 1 PRECEDING AND CURRENT ROW
),
2
) AS MOVING_AVG_LAP_TIME

FROM F1_ANALYTICS_RAW
WHERE LAP_TIME_SEC <= 120.00;
