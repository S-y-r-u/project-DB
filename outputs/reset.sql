USE master

ALTER DATABASE SpaceBookingDB SET SINGLE_USER WITH ROLLBACK IMMEDIATE;

DROP DATABASE IF EXISTS SpaceBookingDB;

SELECT name FROM sys.databases;

SELECT 
    blocked.session_id AS WaitingSessionID,
    blocked.blocking_session_id AS BlockingSessionID,
    blocked.wait_type AS WaitType,
    blocked.wait_time AS WaitTimeMS,
    waiting_text.text AS WaitingQuery,
    blocking_text.text AS BlockingQuery
FROM sys.dm_exec_requests AS blocked
CROSS APPLY sys.dm_exec_sql_text(blocked.sql_handle) AS waiting_text
LEFT JOIN sys.dm_exec_requests AS blocking 
    ON blocked.blocking_session_id = blocking.session_id
OUTER APPLY sys.dm_exec_sql_text(blocking.sql_handle) AS blocking_text
WHERE blocked.blocking_session_id <> 0;