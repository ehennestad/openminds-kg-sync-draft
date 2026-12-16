classdef KgOpenMindsVersionFixture < matlab.unittest.fixtures.Fixture
% KgOpenMindsVersionFixture - Activate the openMINDS version the KG is pinned to
%
%   Selects the openMINDS_MATLAB model version named by the
%   KgOpenMINDSVersion preference, which omkg.internal.checkEnvironment
%   requires, and runs checkEnvironment so the KG link resolver is
%   registered. Teardown restores the previous version. The version switch
%   only takes effect for classes with no instance left in memory, so a
%   test must not leave openMINDS instances behind.
%
%   Usage:
%       testCase.applyFixture(omkg.test.fixtures.KgOpenMindsVersionFixture());
%
%   See also matlab.unittest.fixtures.Fixture, openminds.selectModelVersion

    methods
        function setup(fixture)
            modelVersion = sprintf("v%d.0", omkg.getpref("KgOpenMINDSVersion"));
            previousVersion = string(openminds.getModelVersion());

            if previousVersion == modelVersion
                fixture.SetupDescription = sprintf(...
                    'openMINDS model version %s was already active.', modelVersion);
            else
                fixture.addTeardown(@openminds.selectModelVersion, previousVersion);
                openminds.selectModelVersion(modelVersion);

                fixture.SetupDescription = sprintf(...
                    'Selected openMINDS model version %s.', modelVersion);
                fixture.TeardownDescription = sprintf(...
                    'Restored openMINDS model version %s.', previousVersion);
            end

            omkg.internal.checkEnvironment()
        end
    end
end
