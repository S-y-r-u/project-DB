USE SpaceBookingDB;
GO

DROP INDEX IF EXISTS IX_Bookings_SpaceCode_TimeRange ON Bookings;
DROP INDEX IF EXISTS IX_Bookings_Requester ON Bookings;
DROP INDEX IF EXISTS IX_MaintenanceRecords_Active ON MaintenanceRecords;
DROP INDEX IF EXISTS IX_Facilities_SpaceCode ON Facilities;
DROP INDEX IF EXISTS IX_MIL_MaintenanceId ON MaintenanceImpactLog;
DROP INDEX IF EXISTS IX_BAA_BookingId ON BookingAdvisoryAcknowledgement;
DROP INDEX IF EXISTS IX_BAA_MaintenanceId ON BookingAdvisoryAcknowledgement;
DROP INDEX IF EXISTS IX_MaintenanceRecords_ImpactLevel ON MaintenanceRecords;