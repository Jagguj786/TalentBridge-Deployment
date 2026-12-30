import { LightningElement, wire } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { refreshApex } from '@salesforce/apex';
import { getObjectInfo, getPicklistValues } from 'lightning/uiObjectInfoApi';
import JOB_APPLICATION from '@salesforce/schema/Job_Application__c';
import STATUS_FIELD from '@salesforce/schema/Job_Application__c.Status__c';
import REASON_FIELD from '@salesforce/schema/Job_Application__c.Rejection_Reason__c';
import getOpenApplications from '@salesforce/apex/ApplicationBoardController.getOpenApplications';
import updateApplicationStatus from '@salesforce/apex/ApplicationBoardController.updateApplicationStatus';

const DEBOUNCE_MS = 350;
const DEBUG = true; // set to false to silence the browser console lines

function log(...args) {
    if (DEBUG) {
        // eslint-disable-next-line no-console
        console.log('[applicationBoard]', ...args);
    }
}

function reduceError(error) {
    return error?.body?.message || error?.message || 'Unknown error';
}

export default class ApplicationBoard extends NavigationMixin(LightningElement) {
    searchKey = '';
    wiredResult;          // keeps the whole wire result so refreshApex can use it
    pending = {};         // rows waiting for a rejection reason: { [applicationId]: { reason } }
    versions = {};        // bumped to rebuild a row (resets a combobox after cancel or failure)
    busyId;
    delayTimeout;

    // Picklist values come from Salesforce, using the default record type of the object
    @wire(getObjectInfo, { objectApiName: JOB_APPLICATION })
    objectInfo;

    @wire(getPicklistValues, {
        recordTypeId: '$objectInfo.data.defaultRecordTypeId',
        fieldApiName: STATUS_FIELD
    })
    statusValues;

    @wire(getPicklistValues, {
        recordTypeId: '$objectInfo.data.defaultRecordTypeId',
        fieldApiName: REASON_FIELD
    })
    reasonValues;

    @wire(getOpenApplications, { searchKey: '$searchKey' })
    wiredApplications(result) {
        this.wiredResult = result;
        if (result.data) {
            log('Loaded applications:', result.data.length);
        } else if (result.error) {
            log('Load error:', result.error);
            this.toast('Could not load applications', reduceError(result.error), 'error');
        }
    }

    // ---------- template data ----------

    get statusOptions() {
        return this.toOptions(this.statusValues);
    }

    get reasonOptions() {
        return this.toOptions(this.reasonValues);
    }

    toOptions(picklist) {
        const values = picklist?.data?.values ?? [];
        return values.map((v) => ({ label: v.label, value: v.value }));
    }

    get rows() {
        const data = this.wiredResult?.data ?? [];
        return data.map((app) => {
            const pendingRow = this.pending[app.Id];
            const first = app.Candidate__r?.First_Name__c ?? '';
            const last = app.Candidate__r?.Last_Name__c ?? '';
            const score = app.Candidate__r?.Resume_Score__c;
            return {
                id: app.Id,
                key: `${app.Id}-${this.versions[app.Id] ?? 0}`,
                candidateName: `${first} ${last}`.trim(),
                requisitionTitle: app.Job_Requisition__r?.Title__c,
                appliedDate: app.Applied_Date__c,
                hasScore: score !== undefined && score !== null,
                resumeScore: score,
                status: app.Status__c,
                askReason: Boolean(pendingRow),
                reason: pendingRow ? pendingRow.reason : '',
                disabled: this.busyId === app.Id
            };
        });
    }

    get hasRows() {
        return (this.wiredResult?.data?.length ?? 0) > 0;
    }

    get isLoading() {
        return !this.wiredResult || (!this.wiredResult.data && !this.wiredResult.error);
    }

    // ---------- handlers ----------

    handleSearch(event) {
        const value = event.detail.value;
        window.clearTimeout(this.delayTimeout);
        // Debounce: only search after the user pauses typing
        this.delayTimeout = setTimeout(() => {
            log('Search:', value);
            this.searchKey = value;
        }, DEBOUNCE_MS);
    }

    handleRefresh() {
        log('Manual refresh');
        refreshApex(this.wiredResult);
    }

    handleStatusChange(event) {
        const id = event.target.dataset.id;
        const newStatus = event.detail.value;
        const row = this.rows.find((r) => r.id === id);
        if (!row || row.status === newStatus) {
            return;
        }
        log('Status change', id, row.status, '->', newStatus);

        if (newStatus === 'Rejected') {
            // Rejection needs a reason (validation rule), so ask first
            this.pending = { ...this.pending, [id]: { reason: '' } };
            return;
        }
        this.saveStatus(id, newStatus, null);
    }

    handleReasonChange(event) {
        const id = event.target.dataset.id;
        this.pending = { ...this.pending, [id]: { reason: event.detail.value } };
    }

    handleConfirmReject(event) {
        const id = event.target.dataset.id;
        const reason = this.pending[id]?.reason;
        if (!reason) {
            this.toast('Reason needed', 'Select a rejection reason first.', 'warning');
            return;
        }
        this.saveStatus(id, 'Rejected', reason);
    }

    handleCancelReject(event) {
        this.resetRow(event.target.dataset.id);
    }

    handleOpenRecord(event) {
        event.preventDefault();
        this[NavigationMixin.Navigate]({
            type: 'standard__recordPage',
            attributes: {
                recordId: event.target.dataset.id,
                objectApiName: 'Job_Application__c',
                actionName: 'view'
            }
        });
    }

    // ---------- helpers ----------

    async saveStatus(id, newStatus, reason) {
        this.busyId = id;
        try {
            await updateApplicationStatus({
                applicationId: id,
                newStatus,
                rejectionReason: reason
            });
            log('Saved', id, newStatus);
            this.toast('Status updated', `Application moved to ${newStatus}.`, 'success');
            const next = { ...this.pending };
            delete next[id];
            this.pending = next;
            await refreshApex(this.wiredResult);
        } catch (error) {
            log('Save failed', error);
            this.toast('Could not update status', reduceError(error), 'error');
            this.resetRow(id);
        } finally {
            this.busyId = undefined;
        }
    }

    // Drops the pending state and rebuilds the row so the combobox shows the saved status again
    resetRow(id) {
        const next = { ...this.pending };
        delete next[id];
        this.pending = next;
        this.versions = { ...this.versions, [id]: (this.versions[id] ?? 0) + 1 };
    }

    toast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }
}