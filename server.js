const express = require('express');
const path = require('path');
const app = express();
const PORT = process.env.PORT || 3000;

// 1. Host all your static frontend client assets cleanly
app.use(express.static(path.join(__dirname, 'public')));



// 2. Map direct public alias paths straight to local node_modules assets
app.use('/css', express.static(path.join(__dirname, 'node_modules/bootstrap/dist/css')));
app.use('/js', express.static(path.join(__dirname, 'node_modules/bootstrap/dist/js')));

// NEW: Expose AdminLTE distribution assets
app.use('/adminlte', express.static(path.join(__dirname, 'node_modules/admin-lte/dist')));


/*


// 2. Map direct public alias paths straight to local node_modules assets
app.use('/css', express.static(path.join(__dirname, 'node_modules/bootstrap/dist/css')));
app.use('/js', express.static(path.join(__dirname, 'node_modules/bootstrap/dist/js')));

*/





// 3. API Telemetry Gateway Endpoint (Mocked data loop placeholder)
app.get('/api/telemetry', (req, res) => {
    res.json({
        timestamp: new Date().toISOString(),
        sourceAddress: "0x80",
        addressClaimValid: true,
        networkStats: {
            status: "Active",
            pgnCount: 1042,
            busLoadPercentage: 14
        },
        machineryMetrics: {
            engineSpeedRpm: 1850,
            groundSpeedKmph: 8.4,
            hydraulicPressurePsi: 2150,
            fuelRateLph: 32.7
        }
    });
});

// 4. SPA Catch-All Route: Redirect all unmatched requests back to index.html

/*
app.get('*', (req, res) => {
    res.sendFile(path.join(__dirname, 'public/index.html'));
});
*/

// To this exactly:
app.get(/(.*)/, (req, res) => {
    res.sendFile(path.join(__dirname, 'public/index.html'));
});

app.listen(PORT, () => {
    console.log(`\n✓ OpenStick SPA Engine running smoothly on http://localhost:${PORT}`);
});

