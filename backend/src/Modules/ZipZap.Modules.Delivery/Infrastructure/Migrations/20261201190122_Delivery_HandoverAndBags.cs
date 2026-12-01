using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace ZipZap.Modules.Delivery.Infrastructure.Migrations
{
    /// <inheritdoc />
    public partial class Delivery_HandoverAndBags : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.AddColumn<int>(
                name: "BagCount",
                schema: "delivery",
                table: "deliveries",
                type: "integer",
                nullable: true);

            migrationBuilder.AddColumn<DateTime>(
                name: "HandedOverAtUtc",
                schema: "delivery",
                table: "deliveries",
                type: "timestamp with time zone",
                nullable: true);

            migrationBuilder.AddColumn<Guid>(
                name: "HandedOverBy",
                schema: "delivery",
                table: "deliveries",
                type: "uuid",
                nullable: true);
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropColumn(
                name: "BagCount",
                schema: "delivery",
                table: "deliveries");

            migrationBuilder.DropColumn(
                name: "HandedOverAtUtc",
                schema: "delivery",
                table: "deliveries");

            migrationBuilder.DropColumn(
                name: "HandedOverBy",
                schema: "delivery",
                table: "deliveries");
        }
    }
}
